-- MediMatch AI — Migration 00025: Medicines From a Prescription, Delivered by a Pharmacy
--
--   * pharmacies and pharmacy_staff: staff are invited by Gmail and linked when they sign in
--   * pharmacy_medicines: what a pharmacy sells, with its price and whether it is in stock
--   * prescriptions: a patient's photo in a private bucket, and the lines read from it
--   * cart_items: what the patient is about to order. Prices are never stored here
--   * medicine_orders and medicine_order_items: an order keeps the prices it was placed at
--
-- Placing an order and every later step run in locked functions, so an order cannot be accepted
-- and cancelled at once, and the total always comes from the pharmacy's own prices.

CREATE EXTENSION IF NOT EXISTS pg_trgm WITH SCHEMA extensions;

-- ==============================================================================
-- 1. Pharmacies and Their Staff
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.pharmacies (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    name TEXT NOT NULL UNIQUE CHECK (char_length(name) BETWEEN 2 AND 100),
    address TEXT CHECK (char_length(address) <= 300),
    phone TEXT CHECK (char_length(phone) <= 30),
    is_open BOOLEAN NOT NULL DEFAULT true,
    delivery_fee_bdt INTEGER NOT NULL DEFAULT 60 CHECK (delivery_fee_bdt BETWEEN 0 AND 5000),
    -- Where bKash and Nagad money goes. Without one, patients can only pay cash on delivery
    payment_number TEXT CHECK (payment_number ~ '^01[3-9][0-9]{8}$'),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

DROP TRIGGER IF EXISTS tr_pharmacies_updated_at ON public.pharmacies;
CREATE TRIGGER tr_pharmacies_updated_at
    BEFORE UPDATE ON public.pharmacies
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TABLE IF NOT EXISTS public.pharmacy_staff (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id UUID NOT NULL REFERENCES public.pharmacies(id) ON DELETE CASCADE,
    email TEXT NOT NULL UNIQUE CHECK (email = lower(email) AND email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    -- One account works for one pharmacy
    user_id UUID UNIQUE REFERENCES public.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'invited' CHECK (status IN ('invited', 'active')),
    invited_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    joined_at TIMESTAMPTZ,
    CONSTRAINT active_staff_has_account CHECK ((status = 'active') = (user_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_pharmacy_staff_pharmacy ON public.pharmacy_staff (pharmacy_id);

CREATE OR REPLACE FUNCTION public.runs_pharmacy(p_pharmacy_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.pharmacy_staff
        WHERE pharmacy_id = p_pharmacy_id AND user_id = auth.uid() AND status = 'active'
    );
$$;

-- ==============================================================================
-- 2. Medicines
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.pharmacy_medicines (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id UUID NOT NULL REFERENCES public.pharmacies(id) ON DELETE CASCADE,
    source_id TEXT NOT NULL,
    name TEXT NOT NULL CHECK (char_length(name) BETWEEN 1 AND 200),
    generic_name TEXT,
    strength TEXT,
    form TEXT,
    manufacturer TEXT,
    -- For one tablet or capsule, or one bottle, tube or pack of anything else
    price_bdt NUMERIC(10, 2) NOT NULL CHECK (price_bdt > 0),
    in_stock BOOLEAN NOT NULL DEFAULT true,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT one_source_a_pharmacy UNIQUE (pharmacy_id, source_id)
);
CREATE INDEX IF NOT EXISTS idx_pharmacy_medicines_generic
    ON public.pharmacy_medicines (pharmacy_id, lower(generic_name));

DROP TRIGGER IF EXISTS tr_pharmacy_medicines_updated_at ON public.pharmacy_medicines;
CREATE TRIGGER tr_pharmacy_medicines_updated_at
    BEFORE UPDATE ON public.pharmacy_medicines
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- The closest medicines for each name at once, by brand or generic. Spelling may differ, because
-- names come from handwriting. The API decides which of these are close enough to offer
CREATE OR REPLACE FUNCTION public.find_medicines(p_pharmacy_id UUID, p_names TEXT[], p_limit INTEGER)
RETURNS TABLE (
    query TEXT, id UUID, name TEXT, generic_name TEXT, strength TEXT, form TEXT,
    manufacturer TEXT, price_bdt NUMERIC, in_stock BOOLEAN
)
LANGUAGE sql
STABLE
SET search_path = public, extensions
AS $$
    SELECT q.query, m.id, m.name, m.generic_name, m.strength, m.form, m.manufacturer, m.price_bdt, m.in_stock
    FROM unnest(p_names) AS q(query)
    CROSS JOIN LATERAL (
        SELECT pm.*, GREATEST(
            similarity(lower(pm.name), lower(q.query)),
            similarity(COALESCE(lower(pm.generic_name), ''), lower(q.query))
        ) AS score
        FROM public.pharmacy_medicines pm
        WHERE pm.pharmacy_id = p_pharmacy_id
        ORDER BY score DESC, pm.in_stock DESC, pm.name, pm.id
        LIMIT p_limit
    ) m
    WHERE m.score >= 0.15;
$$;

-- ==============================================================================
-- 3. Prescriptions and the Cart
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.prescriptions (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    patient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    file_path TEXT NOT NULL,
    -- What the model copied from the photo: name, strength, form, dose and duration as written
    lines JSONB NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(lines) = 'array'),
    was_read BOOLEAN NOT NULL DEFAULT false,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_prescriptions_patient ON public.prescriptions (patient_id, created_at DESC);

CREATE TABLE IF NOT EXISTS public.cart_items (
    patient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    medicine_id UUID NOT NULL REFERENCES public.pharmacy_medicines(id) ON DELETE CASCADE,
    quantity INTEGER NOT NULL CHECK (quantity BETWEEN 1 AND 500),
    -- Where the medicine was prescribed: a photo, or a record from a MediMatch doctor
    prescription_id UUID REFERENCES public.prescriptions(id) ON DELETE SET NULL,
    record_id UUID REFERENCES public.medical_records(id) ON DELETE SET NULL,
    added_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (patient_id, medicine_id)
);

-- ==============================================================================
-- 4. Orders
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.medicine_orders (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_no BIGINT GENERATED ALWAYS AS IDENTITY (START WITH 1001) UNIQUE,
    pharmacy_id UUID NOT NULL REFERENCES public.pharmacies(id) ON DELETE RESTRICT,
    patient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'placed'
        CHECK (status IN ('placed', 'accepted', 'packed', 'on_the_way', 'delivered', 'rejected', 'cancelled')),
    recipient_name TEXT NOT NULL CHECK (char_length(recipient_name) BETWEEN 2 AND 100),
    phone TEXT NOT NULL CHECK (phone ~ '^01[3-9][0-9]{8}$'),
    address TEXT NOT NULL CHECK (char_length(address) BETWEEN 10 AND 300),
    note TEXT CHECK (char_length(note) <= 300),
    subtotal_bdt INTEGER NOT NULL CHECK (subtotal_bdt > 0),
    delivery_fee_bdt INTEGER NOT NULL CHECK (delivery_fee_bdt >= 0),
    total_bdt INTEGER GENERATED ALWAYS AS (subtotal_bdt + delivery_fee_bdt) STORED,
    payment_method TEXT NOT NULL CHECK (payment_method IN ('cash', 'bkash', 'nagad')),
    payment_status TEXT NOT NULL
        CHECK (payment_status IN ('on_delivery', 'checking', 'paid', 'not_paid', 'refund_due', 'refunded')),
    sender_number TEXT CHECK (sender_number ~ '^01[3-9][0-9]{8}$'),
    transaction_id TEXT UNIQUE CHECK (transaction_id ~ '^[A-Z0-9]{6,20}$'),
    refund_transaction_id TEXT UNIQUE CHECK (refund_transaction_id ~ '^[A-Z0-9]{6,20}$'),
    -- Why the pharmacy rejected it or the patient cancelled it
    closed_reason TEXT CHECK (char_length(closed_reason) <= 300),
    placed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    accepted_at TIMESTAMPTZ,
    packed_at TIMESTAMPTZ,
    sent_at TIMESTAMPTZ,
    closed_at TIMESTAMPTZ,
    CONSTRAINT online_payment_has_details CHECK (
        (payment_method = 'cash') = (transaction_id IS NULL)
        AND (payment_method = 'cash') = (sender_number IS NULL)
    )
);
CREATE INDEX IF NOT EXISTS idx_medicine_orders_patient ON public.medicine_orders (patient_id, placed_at DESC);
CREATE INDEX IF NOT EXISTS idx_medicine_orders_pharmacy ON public.medicine_orders (pharmacy_id, status, placed_at);

CREATE TABLE IF NOT EXISTS public.medicine_order_items (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    order_id UUID NOT NULL REFERENCES public.medicine_orders(id) ON DELETE CASCADE,
    medicine_id UUID REFERENCES public.pharmacy_medicines(id) ON DELETE SET NULL,
    -- Copied, so a later price or name change never rewrites what was ordered
    name TEXT NOT NULL,
    generic_name TEXT,
    strength TEXT,
    form TEXT,
    unit_price_bdt NUMERIC(10, 2) NOT NULL CHECK (unit_price_bdt > 0),
    quantity INTEGER NOT NULL CHECK (quantity BETWEEN 1 AND 500),
    prescription_id UUID REFERENCES public.prescriptions(id) ON DELETE SET NULL,
    record_id UUID REFERENCES public.medical_records(id) ON DELETE SET NULL
);
CREATE INDEX IF NOT EXISTS idx_medicine_order_items_order ON public.medicine_order_items (order_id);

-- Turns the patient's cart into one order. p_expected_total is what the patient was shown, so a
-- price that changed since is never charged without them seeing it
CREATE OR REPLACE FUNCTION public.place_medicine_order(
    p_patient_id UUID,
    p_pharmacy_id UUID,
    p_recipient_name TEXT,
    p_phone TEXT,
    p_address TEXT,
    p_note TEXT,
    p_method TEXT,
    p_sender_number TEXT,
    p_transaction_id TEXT,
    p_expected_total INTEGER,
    p_max_active INTEGER
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_pharmacy RECORD;
    v_missing TEXT;
    v_subtotal INTEGER;
    v_order RECORD;
BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended(p_patient_id::text, 2));

    SELECT * INTO v_pharmacy FROM public.pharmacies WHERE id = p_pharmacy_id;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Pharmacy not found', 'code', 404);
    END IF;
    IF NOT v_pharmacy.is_open THEN
        RETURN jsonb_build_object('success', false, 'error', v_pharmacy.name || ' is not taking orders right now.', 'code', 409);
    END IF;
    IF p_method <> 'cash' AND v_pharmacy.payment_number IS NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'This pharmacy takes cash on delivery only.', 'code', 400);
    END IF;
    IF (
        SELECT count(*) FROM public.medicine_orders
        WHERE patient_id = p_patient_id AND status IN ('placed', 'accepted', 'packed', 'on_the_way')
    ) >= p_max_active THEN
        RETURN jsonb_build_object('success', false, 'error', 'You already have several orders on the way. Wait for one to arrive first.', 'code', 409);
    END IF;

    -- Prices and stock cannot change while the order is being written
    PERFORM 1 FROM public.pharmacy_medicines m
    JOIN public.cart_items c ON c.medicine_id = m.id
    WHERE c.patient_id = p_patient_id AND m.pharmacy_id = p_pharmacy_id
    FOR SHARE OF m;

    SELECT string_agg(m.name, ', ') FILTER (WHERE NOT m.in_stock), round(sum(m.price_bdt * c.quantity))::INTEGER
    INTO v_missing, v_subtotal
    FROM public.cart_items c JOIN public.pharmacy_medicines m ON m.id = c.medicine_id
    WHERE c.patient_id = p_patient_id AND m.pharmacy_id = p_pharmacy_id;

    IF v_subtotal IS NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'Your cart is empty.', 'code', 400);
    END IF;
    IF v_missing IS NOT NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'Out of stock now: ' || v_missing || '. Remove it or choose another brand.', 'code', 409);
    END IF;
    IF NOT EXISTS (
        SELECT 1 FROM public.cart_items c JOIN public.pharmacy_medicines m ON m.id = c.medicine_id
        WHERE c.patient_id = p_patient_id AND m.pharmacy_id = p_pharmacy_id
          AND (c.prescription_id IS NOT NULL OR c.record_id IS NOT NULL)
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'Add a prescription before ordering. The pharmacy checks it.', 'code', 400);
    END IF;
    IF GREATEST(v_subtotal, 1) + v_pharmacy.delivery_fee_bdt <> p_expected_total THEN
        RETURN jsonb_build_object('success', false, 'error', 'A price changed while you were ordering. Check the new total and confirm again.', 'code', 409);
    END IF;
    IF p_transaction_id IS NOT NULL AND (
        EXISTS (SELECT 1 FROM public.payments WHERE transaction_id = p_transaction_id)
        OR EXISTS (SELECT 1 FROM public.medicine_orders WHERE transaction_id = p_transaction_id)
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'This transaction ID has already been used.', 'code', 409);
    END IF;

    INSERT INTO public.medicine_orders (
        pharmacy_id, patient_id, recipient_name, phone, address, note, subtotal_bdt, delivery_fee_bdt,
        payment_method, payment_status, sender_number, transaction_id
    )
    VALUES (
        p_pharmacy_id, p_patient_id, p_recipient_name, p_phone, p_address, p_note,
        GREATEST(v_subtotal, 1), v_pharmacy.delivery_fee_bdt,
        p_method, CASE WHEN p_method = 'cash' THEN 'on_delivery' ELSE 'checking' END,
        p_sender_number, p_transaction_id
    )
    RETURNING * INTO v_order;

    INSERT INTO public.medicine_order_items (
        order_id, medicine_id, name, generic_name, strength, form, unit_price_bdt, quantity, prescription_id, record_id
    )
    SELECT v_order.id, m.id, m.name, m.generic_name, m.strength, m.form, m.price_bdt, c.quantity, c.prescription_id, c.record_id
    FROM public.cart_items c JOIN public.pharmacy_medicines m ON m.id = c.medicine_id
    WHERE c.patient_id = p_patient_id AND m.pharmacy_id = p_pharmacy_id;

    DELETE FROM public.cart_items c USING public.pharmacy_medicines m
    WHERE m.id = c.medicine_id AND c.patient_id = p_patient_id AND m.pharmacy_id = p_pharmacy_id;

    RETURN jsonb_build_object('success', true, 'order_id', v_order.id, 'order_no', v_order.order_no);
END;
$$;

-- One step of an order. The caller is either the patient or the pharmacy, never both, and an order
-- that isn't theirs is simply not found
CREATE OR REPLACE FUNCTION public.step_medicine_order(
    p_order_id UUID,
    p_action TEXT,
    p_patient_id UUID DEFAULT NULL,
    p_pharmacy_id UUID DEFAULT NULL,
    p_reason TEXT DEFAULT NULL,
    p_money_received BOOLEAN DEFAULT NULL,
    p_refund_transaction_id TEXT DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_order RECORD;
    v_online BOOLEAN;
BEGIN
    SELECT * INTO v_order FROM public.medicine_orders WHERE id = p_order_id FOR UPDATE;
    IF NOT FOUND
       OR (p_patient_id IS NULL) = (p_pharmacy_id IS NULL)
       OR (p_patient_id IS NOT NULL AND v_order.patient_id <> p_patient_id)
       OR (p_pharmacy_id IS NOT NULL AND v_order.pharmacy_id <> p_pharmacy_id) THEN
        RETURN jsonb_build_object('success', false, 'error', 'Order not found', 'code', 404);
    END IF;
    IF (p_action = 'cancel') <> (p_patient_id IS NOT NULL) THEN
        RETURN jsonb_build_object('success', false, 'error', 'That is not yours to do', 'code', 403);
    END IF;
    v_online := v_order.payment_method <> 'cash';

    IF p_action = 'cancel' AND v_order.status IN ('placed', 'accepted') THEN
        -- Money already sent goes back. The pharmacy says if it never arrived
        UPDATE public.medicine_orders
        SET status = 'cancelled', closed_at = now(), closed_reason = p_reason,
            payment_status = CASE WHEN v_online THEN 'refund_due' ELSE 'not_paid' END
        WHERE id = p_order_id;
    ELSIF p_action = 'accept' AND v_order.status = 'placed' THEN
        -- Accepting an order paid by bKash or Nagad means the money was found
        UPDATE public.medicine_orders
        SET status = 'accepted', accepted_at = now(),
            payment_status = CASE WHEN v_online THEN 'paid' ELSE payment_status END
        WHERE id = p_order_id;
    ELSIF p_action = 'pack' AND v_order.status = 'accepted' THEN
        UPDATE public.medicine_orders SET status = 'packed', packed_at = now() WHERE id = p_order_id;
    ELSIF p_action = 'send' AND v_order.status = 'packed' THEN
        UPDATE public.medicine_orders SET status = 'on_the_way', sent_at = now() WHERE id = p_order_id;
    ELSIF p_action = 'deliver' AND v_order.status = 'on_the_way' THEN
        UPDATE public.medicine_orders
        SET status = 'delivered', closed_at = now(), payment_status = 'paid' WHERE id = p_order_id;
    ELSIF p_action = 'reject' AND v_order.status IN ('placed', 'accepted', 'packed', 'on_the_way') THEN
        IF COALESCE(char_length(p_reason), 0) < 3 THEN
            RETURN jsonb_build_object('success', false, 'error', 'Say why, so the patient knows', 'code', 400);
        END IF;
        UPDATE public.medicine_orders
        SET status = 'rejected', closed_at = now(), closed_reason = p_reason,
            payment_status = CASE
                WHEN v_online AND (v_order.payment_status = 'paid' OR COALESCE(p_money_received, true)) THEN 'refund_due'
                ELSE 'not_paid'
            END
        WHERE id = p_order_id;
    ELSIF p_action = 'refund' AND v_order.payment_status = 'refund_due' THEN
        IF p_money_received IS FALSE THEN
            IF v_order.accepted_at IS NOT NULL THEN
                RETURN jsonb_build_object('success', false, 'error', 'This payment was already found when the order was accepted', 'code', 400);
            END IF;
            UPDATE public.medicine_orders SET payment_status = 'not_paid' WHERE id = p_order_id;
        ELSIF p_refund_transaction_id IS NULL THEN
            RETURN jsonb_build_object('success', false, 'error', 'Enter the transaction ID of the refund', 'code', 400);
        ELSE
            UPDATE public.medicine_orders
            SET payment_status = 'refunded', refund_transaction_id = p_refund_transaction_id WHERE id = p_order_id;
        END IF;
    ELSE
        RETURN jsonb_build_object('success', false, 'error', 'The order has already moved on. Refresh to see where it is.', 'code', 409);
    END IF;

    RETURN jsonb_build_object('success', true, 'order_id', p_order_id, 'patient_id', v_order.patient_id);
END;
$$;

-- A transaction ID already used for an order cannot also pay for a visit
CREATE OR REPLACE FUNCTION public.payment_not_used_for_order()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
    IF EXISTS (SELECT 1 FROM public.medicine_orders WHERE transaction_id = NEW.transaction_id) THEN
        RAISE EXCEPTION 'This transaction ID has already been used.' USING ERRCODE = '23505';
    END IF;
    RETURN NEW;
END;
$$;
DROP TRIGGER IF EXISTS tr_payment_not_used_for_order ON public.payments;
CREATE TRIGGER tr_payment_not_used_for_order
    BEFORE INSERT ON public.payments
    FOR EACH ROW EXECUTE FUNCTION public.payment_not_used_for_order();

-- ==============================================================================
-- 5. Row-Level Security. Clients read; only the API writes
-- ==============================================================================
DO $$
DECLARE
    v_table TEXT;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'pharmacies', 'pharmacy_staff', 'pharmacy_medicines', 'prescriptions', 'cart_items',
        'medicine_orders', 'medicine_order_items'
    ] LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', v_table);
        EXECUTE format('REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.%I FROM anon, authenticated', v_table);
    END LOOP;
END $$;

-- What a pharmacy sells is public to anyone signed in
DROP POLICY IF EXISTS "pharmacies_read" ON public.pharmacies;
CREATE POLICY "pharmacies_read" ON public.pharmacies FOR SELECT TO authenticated USING (true);
DROP POLICY IF EXISTS "pharmacy_medicines_read" ON public.pharmacy_medicines;
CREATE POLICY "pharmacy_medicines_read" ON public.pharmacy_medicines FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS "pharmacy_staff_read" ON public.pharmacy_staff;
CREATE POLICY "pharmacy_staff_read" ON public.pharmacy_staff
    FOR SELECT USING (user_id = auth.uid() OR public.is_admin());

DROP POLICY IF EXISTS "cart_items_read" ON public.cart_items;
CREATE POLICY "cart_items_read" ON public.cart_items FOR SELECT USING (patient_id = auth.uid());

DROP POLICY IF EXISTS "medicine_orders_read" ON public.medicine_orders;
CREATE POLICY "medicine_orders_read" ON public.medicine_orders
    FOR SELECT USING (patient_id = auth.uid() OR public.runs_pharmacy(pharmacy_id));

DROP POLICY IF EXISTS "medicine_order_items_read" ON public.medicine_order_items;
CREATE POLICY "medicine_order_items_read" ON public.medicine_order_items
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.medicine_orders o
            WHERE o.id = medicine_order_items.order_id
              AND (o.patient_id = auth.uid() OR public.runs_pharmacy(o.pharmacy_id))
        )
    );

-- A pharmacy sees a prescription only once it is part of an order sent to it
CREATE OR REPLACE FUNCTION public.serves_prescription(p_prescription_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (
        SELECT 1 FROM public.medicine_order_items i
        JOIN public.medicine_orders o ON o.id = i.order_id
        JOIN public.pharmacy_staff s ON s.pharmacy_id = o.pharmacy_id AND s.status = 'active'
        WHERE i.prescription_id = p_prescription_id AND s.user_id = auth.uid()
    );
$$;
DROP POLICY IF EXISTS "prescriptions_read" ON public.prescriptions;
CREATE POLICY "prescriptions_read" ON public.prescriptions
    FOR SELECT USING (patient_id = auth.uid() OR public.serves_prescription(id));

-- ==============================================================================
-- 6. Only the API's service role may call these
-- ==============================================================================
REVOKE ALL ON FUNCTION public.find_medicines(UUID, TEXT[], INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.place_medicine_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.step_medicine_order(UUID, TEXT, UUID, UUID, TEXT, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.payment_not_used_for_order() FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.find_medicines(UUID, TEXT[], INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.place_medicine_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.step_medicine_order(UUID, TEXT, UUID, UUID, TEXT, BOOLEAN, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.runs_pharmacy(UUID) TO anon, authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.serves_prescription(UUID) TO anon, authenticated, service_role;

-- ==============================================================================
-- 7. Private Storage for Prescription Photos
-- ==============================================================================
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema = 'storage' AND table_name = 'buckets') THEN
        INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        VALUES ('prescriptions', 'prescriptions', false, 10485760, ARRAY['image/jpeg'])
        ON CONFLICT (id) DO UPDATE SET public = false;
    END IF;
END $$;

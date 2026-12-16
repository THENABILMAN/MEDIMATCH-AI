-- Checkout on one page: where an order goes decides its delivery fee, coupons take something off the
-- medicines, and an order can be marked as one the patient buys every month.

ALTER TABLE public.pharmacies
    ADD COLUMN IF NOT EXISTS delivery_fee_outside_bdt INTEGER NOT NULL DEFAULT 120
        CHECK (delivery_fee_outside_bdt BETWEEN 0 AND 5000);
COMMENT ON COLUMN public.pharmacies.delivery_fee_bdt IS 'Inside Dhaka City';
COMMENT ON COLUMN public.pharmacies.delivery_fee_outside_bdt IS 'Everywhere else in Bangladesh';

CREATE TABLE IF NOT EXISTS public.pharmacy_coupons (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    pharmacy_id UUID NOT NULL REFERENCES public.pharmacies(id) ON DELETE CASCADE,
    code TEXT NOT NULL CHECK (code ~ '^[A-Z0-9]{3,20}$'),
    percent_off INTEGER NOT NULL CHECK (percent_off BETWEEN 1 AND 90),
    min_subtotal_bdt INTEGER NOT NULL DEFAULT 0 CHECK (min_subtotal_bdt BETWEEN 0 AND 1000000),
    -- The last day it works. Null never ends
    last_day DATE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    UNIQUE (pharmacy_id, code)
);
ALTER TABLE public.pharmacy_coupons ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON public.pharmacy_coupons FROM anon, authenticated;
-- Patients type a code. Only the pharmacy can list them
DROP POLICY IF EXISTS "pharmacy_coupons_read" ON public.pharmacy_coupons;
CREATE POLICY "pharmacy_coupons_read" ON public.pharmacy_coupons
    FOR SELECT USING (public.runs_pharmacy(pharmacy_id));

-- Empty on orders placed before this migration
ALTER TABLE public.medicine_orders
    ADD COLUMN IF NOT EXISTS region TEXT CHECK (char_length(region) <= 60),
    ADD COLUMN IF NOT EXISTS district TEXT CHECK (char_length(district) <= 60),
    ADD COLUMN IF NOT EXISTS area TEXT CHECK (char_length(area) <= 100),
    ADD COLUMN IF NOT EXISTS monthly BOOLEAN NOT NULL DEFAULT false,
    -- Copied, so removing a coupon never changes what was charged
    ADD COLUMN IF NOT EXISTS coupon_code TEXT,
    ADD COLUMN IF NOT EXISTS discount_bdt INTEGER NOT NULL DEFAULT 0
        CHECK (discount_bdt >= 0 AND discount_bdt < subtotal_bdt);
ALTER TABLE public.medicine_orders DROP COLUMN IF EXISTS total_bdt;
ALTER TABLE public.medicine_orders
    ADD COLUMN total_bdt INTEGER GENERATED ALWAYS AS (subtotal_bdt - discount_bdt + delivery_fee_bdt) STORED;

DROP FUNCTION IF EXISTS public.place_medicine_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER);

-- Turns the patient's cart into one order. p_expected_total is what the patient was shown, so a
-- price, fee or coupon that changed since is never charged without them seeing it
CREATE OR REPLACE FUNCTION public.place_medicine_order(
    p_patient_id UUID,
    p_pharmacy_id UUID,
    p_recipient_name TEXT,
    p_phone TEXT,
    p_address TEXT,
    p_region TEXT,
    p_district TEXT,
    p_area TEXT,
    p_note TEXT,
    p_monthly BOOLEAN,
    p_coupon_code TEXT,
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
    v_fee INTEGER;
    v_coupon RECORD;
    v_discount INTEGER := 0;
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
    v_subtotal := GREATEST(v_subtotal, 1);
    v_fee := CASE WHEN p_region = 'Dhaka City' THEN v_pharmacy.delivery_fee_bdt ELSE v_pharmacy.delivery_fee_outside_bdt END;

    IF p_coupon_code IS NOT NULL THEN
        SELECT * INTO v_coupon FROM public.pharmacy_coupons
        WHERE pharmacy_id = p_pharmacy_id AND code = p_coupon_code
          AND (last_day IS NULL OR last_day >= (now() AT TIME ZONE 'Asia/Dhaka')::DATE);
        IF NOT FOUND THEN
            RETURN jsonb_build_object('success', false, 'error', 'This coupon is not valid any more. Remove it and try again.', 'code', 409);
        END IF;
        IF v_subtotal < v_coupon.min_subtotal_bdt THEN
            RETURN jsonb_build_object('success', false, 'error', 'This coupon needs medicines worth at least ৳' || v_coupon.min_subtotal_bdt || '.', 'code', 409);
        END IF;
        IF EXISTS (
            SELECT 1 FROM public.medicine_orders
            WHERE patient_id = p_patient_id AND pharmacy_id = p_pharmacy_id AND coupon_code = p_coupon_code
              AND status NOT IN ('rejected', 'cancelled')
        ) THEN
            RETURN jsonb_build_object('success', false, 'error', 'You have already used this coupon.', 'code', 409);
        END IF;
        -- Off the medicines only, and never the last taka. The apps work it out the same way
        v_discount := LEAST((v_subtotal * v_coupon.percent_off + 50) / 100, v_subtotal - 1);
    END IF;

    IF v_subtotal - v_discount + v_fee <> p_expected_total THEN
        RETURN jsonb_build_object('success', false, 'error', 'A price changed while you were ordering. Check the new total and confirm again.', 'code', 409);
    END IF;
    IF p_transaction_id IS NOT NULL AND (
        EXISTS (SELECT 1 FROM public.payments WHERE transaction_id = p_transaction_id)
        OR EXISTS (SELECT 1 FROM public.medicine_orders WHERE transaction_id = p_transaction_id)
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'This transaction ID has already been used.', 'code', 409);
    END IF;

    INSERT INTO public.medicine_orders (
        pharmacy_id, patient_id, recipient_name, phone, address, region, district, area, note, monthly,
        subtotal_bdt, delivery_fee_bdt, discount_bdt, coupon_code,
        payment_method, payment_status, sender_number, transaction_id
    )
    VALUES (
        p_pharmacy_id, p_patient_id, p_recipient_name, p_phone, p_address, p_region, p_district, p_area, p_note, p_monthly,
        v_subtotal, v_fee, v_discount, p_coupon_code,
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

REVOKE ALL ON FUNCTION public.place_medicine_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.place_medicine_order(UUID, UUID, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, TEXT, BOOLEAN, TEXT, TEXT, TEXT, TEXT, INTEGER, INTEGER) TO service_role;

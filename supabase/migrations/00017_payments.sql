-- MediMatch AI — Migration 00017: bKash and Nagad Payments
--
-- Money never moves through the app. People send it by bKash or Nagad to MediMatch's number and
-- paste the transaction ID. An admin checks it against the money received, then verifies or
-- rejects it. Every change runs in a locked function, and clients can only read their own rows.
--
-- Patients pay a deposit (10% of the doctor's fee) to confirm an appointment. A time is held for
-- them while they pay, and released if no transaction ID arrives in time. If a patient cancels a
-- confirmed appointment, half the deposit is refunded within 24 hours; if the doctor or an admin
-- cancels, all of it is. Doctors pay what they owe MediMatch the same way.
--
-- Doctors listed as 'partner' are MediMatch partners with no account of their own, so they can be
-- booked like registered doctors.

-- ==============================================================================
-- 1. Partner Doctors
-- ==============================================================================
ALTER TABLE public.doctor_profiles DROP CONSTRAINT IF EXISTS doctor_listing_source_valid;
ALTER TABLE public.doctor_profiles ADD CONSTRAINT doctor_listing_source_valid CHECK (
    (listing_source = 'registered' AND user_id IS NOT NULL)
    OR (listing_source IN ('directory', 'partner') AND user_id IS NULL AND listed_name IS NOT NULL)
);

-- ==============================================================================
-- 2. Appointments Hold Their Time While the Deposit Is Paid
-- ==============================================================================
ALTER TABLE public.appointments
    ADD COLUMN IF NOT EXISTS deposit_bdt INTEGER CHECK (deposit_bdt IS NULL OR deposit_bdt > 0),
    ADD COLUMN IF NOT EXISTS hold_expires_at TIMESTAMPTZ,
    ADD COLUMN IF NOT EXISTS cancelled_by TEXT
        CHECK (cancelled_by IS NULL OR cancelled_by IN ('patient', 'doctor', 'admin', 'system'));

-- A held time counts as taken, so two patients can never pay for the same slot
DROP INDEX IF EXISTS public.idx_appointments_slot_booked;
CREATE UNIQUE INDEX idx_appointments_slot_booked
    ON public.appointments (slot_id)
    WHERE status IN ('pending_payment', 'booked');

DROP INDEX IF EXISTS public.idx_appointments_patient_active;
CREATE INDEX idx_appointments_patient_active
    ON public.appointments (patient_id, scheduled_start)
    WHERE status IN ('pending_payment', 'booked');

CREATE INDEX IF NOT EXISTS idx_appointments_holds
    ON public.appointments (hold_expires_at)
    WHERE status = 'pending_payment' AND hold_expires_at IS NOT NULL;

-- ==============================================================================
-- 3. Payments
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.payments (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    payer_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
    purpose TEXT NOT NULL CHECK (purpose IN ('appointment_deposit', 'doctor_dues')),
    appointment_id UUID REFERENCES public.appointments(id) ON DELETE RESTRICT,
    doctor_id UUID REFERENCES public.doctor_profiles(id) ON DELETE RESTRICT,
    charge_ids UUID[] NOT NULL DEFAULT '{}',
    amount_bdt INTEGER NOT NULL CHECK (amount_bdt > 0),
    method TEXT NOT NULL CHECK (method IN ('bkash', 'nagad')),
    sender_number TEXT NOT NULL CHECK (sender_number ~ '^01[3-9][0-9]{8}$'),
    transaction_id TEXT NOT NULL CHECK (transaction_id ~ '^[A-Z0-9]{6,20}$'),
    status TEXT NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'verified', 'rejected')),
    review_note TEXT CHECK (char_length(review_note) <= 500),
    reviewed_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    reviewed_at TIMESTAMPTZ,
    refund_bdt INTEGER CHECK (refund_bdt IS NULL OR refund_bdt > 0),
    refund_due_by TIMESTAMPTZ,
    refund_transaction_id TEXT CHECK (refund_transaction_id IS NULL OR refund_transaction_id ~ '^[A-Z0-9]{6,20}$'),
    refunded_at TIMESTAMPTZ,
    refunded_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT payment_target CHECK (
        (purpose = 'appointment_deposit' AND appointment_id IS NOT NULL)
        OR (purpose = 'doctor_dues' AND doctor_id IS NOT NULL AND cardinality(charge_ids) > 0)
    ),
    CONSTRAINT refund_only_after_verification CHECK (refund_bdt IS NULL OR status = 'verified')
);

-- A transaction ID can be claimed once, whoever claims it
CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_transaction ON public.payments (transaction_id);
-- At most one deposit in review or accepted for each appointment
CREATE UNIQUE INDEX IF NOT EXISTS idx_payments_one_live_deposit
    ON public.payments (appointment_id) WHERE status IN ('pending', 'verified');
CREATE INDEX IF NOT EXISTS idx_payments_status ON public.payments (status, created_at);
CREATE INDEX IF NOT EXISTS idx_payments_payer ON public.payments (payer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_payments_refunds
    ON public.payments (refund_due_by) WHERE refund_bdt IS NOT NULL AND refunded_at IS NULL;

DROP TRIGGER IF EXISTS tr_payments_updated_at ON public.payments;
CREATE TRIGGER tr_payments_updated_at
    BEFORE UPDATE ON public.payments
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.payments FROM anon, authenticated;
DROP POLICY IF EXISTS "payments_read_own_or_admin" ON public.payments;
CREATE POLICY "payments_read_own_or_admin" ON public.payments
    FOR SELECT USING (payer_id = auth.uid() OR public.is_admin());

-- ==============================================================================
-- 4. Releasing Unpaid Holds
-- ==============================================================================
-- Called before every booking and every list of open times, so an expired hold is released the
-- moment anyone could use the time. A hold stops expiring once a transaction ID is submitted.
CREATE OR REPLACE FUNCTION public.release_expired_holds()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    WITH expired AS (
        UPDATE public.appointments
        SET status = 'cancelled', cancelled_by = 'system', hold_expires_at = NULL
        WHERE status = 'pending_payment' AND hold_expires_at IS NOT NULL AND hold_expires_at < now()
        RETURNING slot_id
    )
    UPDATE public.availability_slots s SET is_booked = false
    FROM expired WHERE s.id = expired.slot_id;
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

-- ==============================================================================
-- 5. Booking Holds the Time
-- ==============================================================================
DROP FUNCTION IF EXISTS public.book_appointment_atomic(UUID, UUID, INTEGER);

CREATE OR REPLACE FUNCTION public.book_appointment_atomic(
    p_slot_id UUID,
    p_patient_id UUID,
    p_max_active INTEGER,
    p_deposit_percent INTEGER,
    p_hold_minutes INTEGER
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_slot RECORD;
    v_doctor RECORD;
    v_appointment RECORD;
BEGIN
    PERFORM public.release_expired_holds();

    SELECT * INTO v_slot FROM public.availability_slots WHERE id = p_slot_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Availability slot not found', 'code', 404);
    END IF;
    IF v_slot.is_booked THEN
        RETURN jsonb_build_object('success', false, 'error', 'This slot has already been booked by another patient', 'code', 409);
    END IF;
    IF v_slot.start_time <= now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'Cannot book an appointment slot in the past', 'code', 400);
    END IF;

    SELECT * INTO v_doctor FROM public.doctor_profiles WHERE id = v_slot.doctor_id;
    IF NOT FOUND OR v_doctor.verification_status != 'approved' OR v_doctor.listing_source = 'directory' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Doctor is not approved for appointment bookings', 'code', 400);
    END IF;
    IF v_doctor.user_id = p_patient_id THEN
        RETURN jsonb_build_object('success', false, 'error', 'Doctors cannot book their own appointment slots', 'code', 400);
    END IF;
    IF v_doctor.consultation_fee IS NULL OR v_doctor.consultation_fee <= 0 THEN
        RETURN jsonb_build_object('success', false, 'error', 'This doctor has not set a fee yet, so they cannot be booked online.', 'code', 400);
    END IF;

    -- Taken after the slot lock, so one patient's simultaneous bookings count correctly
    PERFORM pg_advisory_xact_lock(hashtextextended(p_patient_id::text, 0));

    IF (
        SELECT count(*) FROM public.appointments
        WHERE patient_id = p_patient_id AND status IN ('pending_payment', 'booked') AND scheduled_start > now()
    ) >= p_max_active THEN
        RETURN jsonb_build_object('success', false, 'error', 'You have reached the limit of upcoming appointments. Cancel one to book another.', 'code', 409);
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.appointments
        WHERE patient_id = p_patient_id AND status IN ('pending_payment', 'booked')
          AND tstzrange(scheduled_start, scheduled_end) && tstzrange(v_slot.start_time, v_slot.end_time)
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'You already have an appointment at this time.', 'code', 409);
    END IF;

    UPDATE public.availability_slots SET is_booked = true WHERE id = p_slot_id;

    INSERT INTO public.appointments (
        patient_id, doctor_id, slot_id, status, scheduled_start, scheduled_end, deposit_bdt, hold_expires_at
    )
    VALUES (
        p_patient_id, v_slot.doctor_id, p_slot_id, 'pending_payment', v_slot.start_time, v_slot.end_time,
        GREATEST(1, ceil(v_doctor.consultation_fee * p_deposit_percent / 100.0)::INTEGER),
        now() + make_interval(mins => p_hold_minutes)
    )
    RETURNING * INTO v_appointment;

    RETURN jsonb_build_object('success', true, 'appointment_id', v_appointment.id, 'doctor_id', v_appointment.doctor_id);
END;
$$;

-- ==============================================================================
-- 6. Paying a Deposit
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.submit_deposit_payment(
    p_appointment_id UUID,
    p_patient_id UUID,
    p_method TEXT,
    p_sender_number TEXT,
    p_transaction_id TEXT
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_appointment RECORD;
    v_payment RECORD;
BEGIN
    PERFORM public.release_expired_holds();

    SELECT * INTO v_appointment FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
    IF NOT FOUND OR v_appointment.patient_id <> p_patient_id THEN
        RETURN jsonb_build_object('success', false, 'error', 'Appointment not found', 'code', 404);
    END IF;
    IF v_appointment.status = 'cancelled' AND v_appointment.cancelled_by = 'system' THEN
        RETURN jsonb_build_object('success', false, 'error', 'This booking ran out of time and the slot was released. Please book again.', 'code', 410);
    END IF;
    IF v_appointment.status <> 'pending_payment' THEN
        RETURN jsonb_build_object('success', false, 'error', 'This appointment is not waiting for a payment.', 'code', 409);
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.payments WHERE appointment_id = p_appointment_id AND status IN ('pending', 'verified')
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'A payment for this appointment is already being checked.', 'code', 409);
    END IF;
    IF EXISTS (SELECT 1 FROM public.payments WHERE transaction_id = p_transaction_id) THEN
        RETURN jsonb_build_object('success', false, 'error', 'This transaction ID has already been used.', 'code', 409);
    END IF;

    INSERT INTO public.payments (payer_id, purpose, appointment_id, doctor_id, amount_bdt, method, sender_number, transaction_id)
    VALUES (p_patient_id, 'appointment_deposit', p_appointment_id, v_appointment.doctor_id,
            v_appointment.deposit_bdt, p_method, p_sender_number, p_transaction_id)
    RETURNING * INTO v_payment;

    -- The money may already be sent, so the time is held until an admin has checked it
    UPDATE public.appointments SET hold_expires_at = NULL WHERE id = p_appointment_id;

    RETURN jsonb_build_object('success', true, 'payment_id', v_payment.id);
END;
$$;

-- ==============================================================================
-- 7. Paying What a Doctor Owes
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.submit_dues_payment(
    p_doctor_user_id UUID,
    p_method TEXT,
    p_sender_number TEXT,
    p_transaction_id TEXT
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_doctor_id UUID;
    v_charges UUID[];
    v_total INTEGER;
    v_payment RECORD;
BEGIN
    SELECT id INTO v_doctor_id FROM public.doctor_profiles WHERE user_id = p_doctor_user_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Doctor profile not found', 'code', 404);
    END IF;
    IF EXISTS (SELECT 1 FROM public.payments WHERE transaction_id = p_transaction_id) THEN
        RETURN jsonb_build_object('success', false, 'error', 'This transaction ID has already been used.', 'code', 409);
    END IF;

    -- Everything owed that is not already part of a payment being checked
    SELECT array_agg(c.id ORDER BY c.created_at), sum(c.amount_bdt)
    INTO v_charges, v_total
    FROM public.billing_charges c
    WHERE c.doctor_id = v_doctor_id AND c.status = 'owed'
      AND NOT EXISTS (
          SELECT 1 FROM public.payments p
          WHERE p.status = 'pending' AND c.id = ANY (p.charge_ids)
      );

    IF v_total IS NULL OR v_total <= 0 THEN
        RETURN jsonb_build_object('success', false, 'error', 'You have nothing to pay right now.', 'code', 400);
    END IF;

    INSERT INTO public.payments (payer_id, purpose, doctor_id, charge_ids, amount_bdt, method, sender_number, transaction_id)
    VALUES (p_doctor_user_id, 'doctor_dues', v_doctor_id, v_charges, v_total, p_method, p_sender_number, p_transaction_id)
    RETURNING * INTO v_payment;

    RETURN jsonb_build_object('success', true, 'payment_id', v_payment.id);
END;
$$;

-- ==============================================================================
-- 8. An Admin Checks a Payment
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.review_payment(
    p_payment_id UUID,
    p_admin_id UUID,
    p_approve BOOLEAN,
    p_note TEXT
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_payment RECORD;
    v_appointment RECORD;
BEGIN
    SELECT * INTO v_payment FROM public.payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Payment not found', 'code', 404);
    END IF;
    IF v_payment.status <> 'pending' THEN
        RETURN jsonb_build_object('success', false, 'error', 'This payment has already been checked.', 'code', 409);
    END IF;
    IF v_payment.payer_id = p_admin_id THEN
        RETURN jsonb_build_object('success', false, 'error', 'Another admin must check your own payment.', 'code', 403);
    END IF;

    UPDATE public.payments
    SET status = CASE WHEN p_approve THEN 'verified' ELSE 'rejected' END,
        review_note = p_note, reviewed_by = p_admin_id, reviewed_at = now()
    WHERE id = p_payment_id;

    IF v_payment.purpose = 'appointment_deposit' THEN
        SELECT * INTO v_appointment FROM public.appointments WHERE id = v_payment.appointment_id FOR UPDATE;
        IF p_approve THEN
            UPDATE public.appointments SET status = 'booked', hold_expires_at = NULL
            WHERE id = v_payment.appointment_id AND status = 'pending_payment';
        ELSE
            UPDATE public.appointments SET status = 'cancelled', cancelled_by = 'admin', hold_expires_at = NULL
            WHERE id = v_payment.appointment_id AND status = 'pending_payment';
            UPDATE public.availability_slots SET is_booked = false WHERE id = v_appointment.slot_id;
        END IF;
    ELSIF p_approve THEN
        UPDATE public.billing_charges SET status = 'paid', settled_at = now()
        WHERE id = ANY (v_payment.charge_ids) AND status = 'owed';
    END IF;

    RETURN jsonb_build_object('success', true, 'purpose', v_payment.purpose, 'appointment_id', v_payment.appointment_id);
END;
$$;

-- ==============================================================================
-- 9. Cancelling, With a Refund When a Deposit Was Paid
-- ==============================================================================
DROP FUNCTION IF EXISTS public.cancel_appointment_atomic(UUID);

CREATE OR REPLACE FUNCTION public.cancel_appointment_atomic(
    p_appointment_id UUID,
    p_cancelled_by TEXT,
    p_patient_refund_percent INTEGER,
    p_refund_hours INTEGER
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_appointment RECORD;
    v_payment RECORD;
    v_refund INTEGER;
BEGIN
    SELECT * INTO v_appointment FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Appointment not found', 'code', 404);
    END IF;
    IF v_appointment.status = 'cancelled' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Appointment is already cancelled', 'code', 400);
    END IF;
    IF v_appointment.status = 'completed' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Cannot cancel an appointment that is already completed', 'code', 400);
    END IF;
    IF v_appointment.scheduled_start <= now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'Cannot cancel an appointment that has already started', 'code', 400);
    END IF;
    IF EXISTS (SELECT 1 FROM public.payments WHERE appointment_id = p_appointment_id AND status = 'pending') THEN
        RETURN jsonb_build_object('success', false, 'error', 'The payment is still being checked. You can cancel once it has been confirmed.', 'code', 409);
    END IF;

    UPDATE public.appointments
    SET status = 'cancelled', cancelled_by = p_cancelled_by, hold_expires_at = NULL
    WHERE id = p_appointment_id;

    -- Only frees the slot if nobody else holds it
    UPDATE public.availability_slots s SET is_booked = false
    WHERE s.id = v_appointment.slot_id
      AND NOT EXISTS (
          SELECT 1 FROM public.appointments a
          WHERE a.slot_id = s.id AND a.status IN ('pending_payment', 'booked') AND a.id <> p_appointment_id
      );

    SELECT * INTO v_payment FROM public.payments
    WHERE appointment_id = p_appointment_id AND status = 'verified' FOR UPDATE;
    IF FOUND THEN
        v_refund := CASE
            WHEN p_cancelled_by = 'patient' THEN floor(v_payment.amount_bdt * p_patient_refund_percent / 100.0)::INTEGER
            ELSE v_payment.amount_bdt
        END;
        IF v_refund > 0 THEN
            UPDATE public.payments
            SET refund_bdt = v_refund, refund_due_by = now() + make_interval(hours => p_refund_hours)
            WHERE id = v_payment.id;
        END IF;
    END IF;

    RETURN jsonb_build_object('success', true, 'refund_bdt', COALESCE(v_refund, 0));
END;
$$;

CREATE OR REPLACE FUNCTION public.mark_refund_sent(
    p_payment_id UUID,
    p_admin_id UUID,
    p_transaction_id TEXT
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_payment RECORD;
BEGIN
    SELECT * INTO v_payment FROM public.payments WHERE id = p_payment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Payment not found', 'code', 404);
    END IF;
    IF v_payment.refund_bdt IS NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'No refund is due on this payment.', 'code', 400);
    END IF;
    IF v_payment.refunded_at IS NOT NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'This refund has already been sent.', 'code', 409);
    END IF;

    UPDATE public.payments
    SET refund_transaction_id = p_transaction_id, refunded_at = now(), refunded_by = p_admin_id
    WHERE id = p_payment_id;
    RETURN jsonb_build_object('success', true);
END;
$$;

-- A deposit is only taken for a confirmed booking, so completing needs one
CREATE OR REPLACE FUNCTION public.complete_appointment_atomic(p_appointment_id UUID)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_appointment RECORD;
BEGIN
    SELECT * INTO v_appointment FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Appointment not found', 'code', 404);
    END IF;
    IF v_appointment.status = 'pending_payment' THEN
        RETURN jsonb_build_object('success', false, 'error', 'This appointment was never confirmed, because its deposit was not paid', 'code', 400);
    END IF;
    IF v_appointment.status = 'cancelled' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Cannot complete a cancelled appointment', 'code', 400);
    END IF;
    IF v_appointment.status = 'completed' THEN
        RETURN jsonb_build_object('success', false, 'error', 'This appointment is already completed', 'code', 400);
    END IF;
    IF v_appointment.scheduled_start > now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'Cannot complete an appointment before it starts', 'code', 400);
    END IF;

    UPDATE public.appointments SET status = 'completed' WHERE id = p_appointment_id;
    RETURN jsonb_build_object('success', true);
END;
$$;

REVOKE ALL ON FUNCTION public.release_expired_holds() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.book_appointment_atomic(UUID, UUID, INTEGER, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.submit_deposit_payment(UUID, UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.submit_dues_payment(UUID, TEXT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.review_payment(UUID, UUID, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.cancel_appointment_atomic(UUID, TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mark_refund_sent(UUID, UUID, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.release_expired_holds() TO service_role;
GRANT EXECUTE ON FUNCTION public.book_appointment_atomic(UUID, UUID, INTEGER, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.submit_deposit_payment(UUID, UUID, TEXT, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.submit_dues_payment(UUID, TEXT, TEXT, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.review_payment(UUID, UUID, BOOLEAN, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.cancel_appointment_atomic(UUID, TEXT, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.mark_refund_sent(UUID, UUID, TEXT) TO service_role;

-- ==============================================================================
-- 10. Prices Doctors Pay
-- ==============================================================================
-- Set on the owner's instruction to choose sensible prices. An admin can change them at /admin/billing
UPDATE public.billing_settings
SET booking_fee_bdt = COALESCE(booking_fee_bdt, 50),
    subscription_monthly_bdt = COALESCE(subscription_monthly_bdt, 1500);

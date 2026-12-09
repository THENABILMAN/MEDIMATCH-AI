-- MediMatch AI — Migration 00020: Serial Numbers Instead of Time Slots
--
-- Chambers in Bangladesh do not book times. A doctor sits on set days from a set hour, such as
-- 4:00 PM, and patients take the next serial: 1, 2, 3. This replaces time slots for every doctor.
--
--   * chamber_schedules: the weekly plan. One sitting a weekday, with a start time, the most
--     serials it takes and about how long each patient takes, for an estimated turn time
--   * chamber_closures: a date the doctor will not sit, such as a holiday
--   * appointments gain visit_date, serial_no and session_start. scheduled_start becomes the
--     estimated turn, so the rules and screens built on it keep working
--   * A serial is never given twice for a doctor's day, even after a cancellation, so a number a
--     patient was told never changes hands
--
-- Weekdays count as Postgres and JavaScript do: 0 is Sunday, 6 is Saturday. Times are Dhaka time.

-- ==============================================================================
-- 1. The Weekly Chamber Plan
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.chamber_schedules (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    doctor_id UUID NOT NULL REFERENCES public.doctor_profiles(id) ON DELETE CASCADE,
    weekday SMALLINT NOT NULL CHECK (weekday BETWEEN 0 AND 6),
    start_time TIME NOT NULL,
    max_serials INTEGER NOT NULL DEFAULT 30 CHECK (max_serials BETWEEN 1 AND 200),
    minutes_per_patient INTEGER NOT NULL DEFAULT 10 CHECK (minutes_per_patient BETWEEN 2 AND 120),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT one_sitting_a_weekday UNIQUE (doctor_id, weekday)
);

DROP TRIGGER IF EXISTS tr_chamber_schedules_updated_at ON public.chamber_schedules;
CREATE TRIGGER tr_chamber_schedules_updated_at
    BEFORE UPDATE ON public.chamber_schedules
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

CREATE TABLE IF NOT EXISTS public.chamber_closures (
    doctor_id UUID NOT NULL REFERENCES public.doctor_profiles(id) ON DELETE CASCADE,
    closed_on DATE NOT NULL,
    reason TEXT CHECK (char_length(reason) <= 200),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (doctor_id, closed_on)
);

-- Public: patients see when an approved doctor sits. Only the API writes
ALTER TABLE public.chamber_schedules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chamber_closures ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.chamber_schedules FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.chamber_closures FROM anon, authenticated;

DROP POLICY IF EXISTS "chamber_schedules_read" ON public.chamber_schedules;
CREATE POLICY "chamber_schedules_read" ON public.chamber_schedules
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.doctor_profiles dp
            WHERE dp.id = chamber_schedules.doctor_id
              AND (dp.verification_status = 'approved' OR dp.user_id = auth.uid())
        )
        OR public.is_admin()
    );

DROP POLICY IF EXISTS "chamber_closures_read" ON public.chamber_closures;
CREATE POLICY "chamber_closures_read" ON public.chamber_closures
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.doctor_profiles dp
            WHERE dp.id = chamber_closures.doctor_id
              AND (dp.verification_status = 'approved' OR dp.user_id = auth.uid())
        )
        OR public.is_admin()
    );

-- ==============================================================================
-- 2. Appointments Carry a Serial
-- ==============================================================================
ALTER TABLE public.appointments
    ADD COLUMN IF NOT EXISTS visit_date DATE,
    ADD COLUMN IF NOT EXISTS serial_no INTEGER CHECK (serial_no IS NULL OR serial_no > 0),
    ADD COLUMN IF NOT EXISTS session_start TIMESTAMPTZ;

-- Appointments made with time slots become serials in the order of their times
WITH numbered AS (
    SELECT id,
           (scheduled_start AT TIME ZONE 'Asia/Dhaka')::date AS day,
           row_number() OVER (
               PARTITION BY doctor_id, (scheduled_start AT TIME ZONE 'Asia/Dhaka')::date
               ORDER BY scheduled_start, created_at
           ) AS serial
    FROM public.appointments
    WHERE serial_no IS NULL AND scheduled_start IS NOT NULL
)
UPDATE public.appointments a
SET visit_date = n.day, serial_no = n.serial, session_start = a.scheduled_start
FROM numbered n
WHERE a.id = n.id;

CREATE UNIQUE INDEX IF NOT EXISTS idx_appointments_serial
    ON public.appointments (doctor_id, visit_date, serial_no)
    WHERE serial_no IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_appointments_doctor_day
    ON public.appointments (doctor_id, visit_date, status);

-- ==============================================================================
-- 3. Time Slots Go
-- ==============================================================================
DROP INDEX IF EXISTS public.idx_appointments_slot_booked;
DROP FUNCTION IF EXISTS public.book_appointment_atomic(UUID, UUID);
DROP FUNCTION IF EXISTS public.book_appointment_atomic(UUID, UUID, INTEGER);
DROP FUNCTION IF EXISTS public.book_appointment_atomic(UUID, UUID, INTEGER, INTEGER, INTEGER);
ALTER TABLE public.appointments DROP COLUMN IF EXISTS slot_id;
DROP TABLE IF EXISTS public.availability_slots CASCADE;

-- ==============================================================================
-- 4. Releasing Unpaid Holds
-- ==============================================================================
-- The serial stays used, so numbers given out never change hands
CREATE OR REPLACE FUNCTION public.release_expired_holds()
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_count INTEGER;
BEGIN
    UPDATE public.appointments
    SET status = 'cancelled', cancelled_by = 'system', hold_expires_at = NULL
    WHERE status = 'pending_payment' AND hold_expires_at IS NOT NULL AND hold_expires_at < now();
    GET DIAGNOSTICS v_count = ROW_COUNT;
    RETURN v_count;
END;
$$;

-- ==============================================================================
-- 5. Taking a Serial
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.book_serial_atomic(
    p_doctor_id UUID,
    p_visit_date DATE,
    p_patient_id UUID,
    p_max_active INTEGER,
    p_deposit_percent INTEGER,
    p_hold_minutes INTEGER,
    p_max_days_ahead INTEGER
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_doctor RECORD;
    v_schedule RECORD;
    v_session_start TIMESTAMPTZ;
    v_today DATE := (now() AT TIME ZONE 'Asia/Dhaka')::date;
    v_taken INTEGER;
    v_serial INTEGER;
    v_turn TIMESTAMPTZ;
    v_appointment RECORD;
BEGIN
    PERFORM public.release_expired_holds();

    SELECT * INTO v_doctor FROM public.doctor_profiles WHERE id = p_doctor_id;
    IF NOT FOUND OR v_doctor.verification_status != 'approved' OR v_doctor.listing_source = 'directory' THEN
        RETURN jsonb_build_object('success', false, 'error', 'This doctor cannot be booked online.', 'code', 400);
    END IF;
    IF v_doctor.user_id = p_patient_id THEN
        RETURN jsonb_build_object('success', false, 'error', 'Doctors cannot take a serial with themselves.', 'code', 400);
    END IF;
    IF v_doctor.consultation_fee IS NULL OR v_doctor.consultation_fee <= 0 THEN
        RETURN jsonb_build_object('success', false, 'error', 'This doctor has not set a fee yet, so they cannot be booked online.', 'code', 400);
    END IF;
    IF p_visit_date < v_today OR p_visit_date > v_today + p_max_days_ahead THEN
        RETURN jsonb_build_object('success', false, 'error', 'Serials can be taken for the next ' || p_max_days_ahead || ' days.', 'code', 400);
    END IF;

    -- Locking the sitting makes serials for this doctor's day come out one at a time
    SELECT * INTO v_schedule FROM public.chamber_schedules
    WHERE doctor_id = p_doctor_id AND weekday = extract(dow FROM p_visit_date)::int
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'The doctor does not sit on that day.', 'code', 400);
    END IF;
    IF EXISTS (SELECT 1 FROM public.chamber_closures WHERE doctor_id = p_doctor_id AND closed_on = p_visit_date) THEN
        RETURN jsonb_build_object('success', false, 'error', 'The doctor is not sitting on that day.', 'code', 409);
    END IF;

    v_session_start := (p_visit_date + v_schedule.start_time) AT TIME ZONE 'Asia/Dhaka';
    IF v_session_start <= now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'Serials for that day have closed. Choose another day.', 'code', 400);
    END IF;

    -- Taken after the sitting lock, so one patient's simultaneous requests count correctly
    PERFORM pg_advisory_xact_lock(hashtextextended(p_patient_id::text, 0));

    IF (
        SELECT count(*) FROM public.appointments
        WHERE patient_id = p_patient_id AND status IN ('pending_payment', 'booked')
          AND COALESCE(session_start, scheduled_start) > now()
    ) >= p_max_active THEN
        RETURN jsonb_build_object('success', false, 'error', 'You have reached the limit of upcoming appointments. Cancel one to book another.', 'code', 409);
    END IF;

    IF EXISTS (
        SELECT 1 FROM public.appointments
        WHERE patient_id = p_patient_id AND doctor_id = p_doctor_id AND visit_date = p_visit_date
          AND status IN ('pending_payment', 'booked')
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'You already have a serial with this doctor on that day.', 'code', 409);
    END IF;

    SELECT count(*) INTO v_taken FROM public.appointments
    WHERE doctor_id = p_doctor_id AND visit_date = p_visit_date AND status <> 'cancelled';
    IF v_taken >= v_schedule.max_serials THEN
        RETURN jsonb_build_object('success', false, 'error', 'All serials for that day are taken. Choose another day.', 'code', 409);
    END IF;

    SELECT COALESCE(max(serial_no), 0) + 1 INTO v_serial FROM public.appointments
    WHERE doctor_id = p_doctor_id AND visit_date = p_visit_date;
    v_turn := v_session_start + make_interval(mins => (v_serial - 1) * v_schedule.minutes_per_patient);

    INSERT INTO public.appointments (
        patient_id, doctor_id, status, visit_date, serial_no, session_start,
        scheduled_start, scheduled_end, deposit_bdt, hold_expires_at
    )
    VALUES (
        p_patient_id, p_doctor_id, 'pending_payment', p_visit_date, v_serial, v_session_start,
        v_turn, v_turn + make_interval(mins => v_schedule.minutes_per_patient),
        GREATEST(1, ceil(v_doctor.consultation_fee * p_deposit_percent / 100.0)::INTEGER),
        now() + make_interval(mins => p_hold_minutes)
    )
    RETURNING * INTO v_appointment;

    RETURN jsonb_build_object(
        'success', true,
        'appointment_id', v_appointment.id,
        'doctor_id', v_appointment.doctor_id,
        'serial_no', v_serial
    );
END;
$$;

-- ==============================================================================
-- 6. An Admin Checks a Payment. A rejected deposit releases the serial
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
        IF p_approve THEN
            UPDATE public.appointments SET status = 'booked', hold_expires_at = NULL
            WHERE id = v_payment.appointment_id AND status = 'pending_payment';
        ELSE
            UPDATE public.appointments SET status = 'cancelled', cancelled_by = 'admin', hold_expires_at = NULL
            WHERE id = v_payment.appointment_id AND status = 'pending_payment';
        END IF;
    ELSIF p_approve THEN
        UPDATE public.billing_charges SET status = 'paid', settled_at = now()
        WHERE id = ANY (v_payment.charge_ids) AND status = 'owed';
    END IF;

    RETURN jsonb_build_object('success', true, 'purpose', v_payment.purpose, 'appointment_id', v_payment.appointment_id);
END;
$$;

-- ==============================================================================
-- 7. Cancelling, Seeing and Not Coming
-- ==============================================================================
-- A visit can be cancelled until the chamber opens that day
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
    IF v_appointment.status IN ('completed', 'no_show') THEN
        RETURN jsonb_build_object('success', false, 'error', 'This visit is already over', 'code', 400);
    END IF;
    IF COALESCE(v_appointment.session_start, v_appointment.scheduled_start) <= now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'The chamber has already opened for this visit, so it cannot be cancelled', 'code', 400);
    END IF;
    IF EXISTS (SELECT 1 FROM public.payments WHERE appointment_id = p_appointment_id AND status = 'pending') THEN
        RETURN jsonb_build_object('success', false, 'error', 'The payment is still being checked. You can cancel once it has been confirmed.', 'code', 409);
    END IF;

    UPDATE public.appointments
    SET status = 'cancelled', cancelled_by = p_cancelled_by, hold_expires_at = NULL
    WHERE id = p_appointment_id;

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

-- Once the chamber has opened, the doctor marks each serial seen, whatever its estimated turn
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
    IF v_appointment.status IN ('completed', 'no_show') THEN
        RETURN jsonb_build_object('success', false, 'error', 'This visit is already marked', 'code', 400);
    END IF;
    IF COALESCE(v_appointment.session_start, v_appointment.scheduled_start) > now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'The chamber has not opened for this visit yet', 'code', 400);
    END IF;

    UPDATE public.appointments SET status = 'completed' WHERE id = p_appointment_id;
    RETURN jsonb_build_object('success', true);
END;
$$;

-- A patient who did not come keeps nothing back: the deposit holds the serial
CREATE OR REPLACE FUNCTION public.mark_no_show_atomic(p_appointment_id UUID)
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
    IF v_appointment.status <> 'booked' THEN
        RETURN jsonb_build_object('success', false, 'error', 'Only a confirmed serial can be marked as not coming', 'code', 400);
    END IF;
    IF COALESCE(v_appointment.session_start, v_appointment.scheduled_start) > now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'The chamber has not opened for this visit yet', 'code', 400);
    END IF;

    UPDATE public.appointments SET status = 'no_show' WHERE id = p_appointment_id;
    RETURN jsonb_build_object('success', true);
END;
$$;

-- ==============================================================================
-- 8. Only the API's service role may call these
-- ==============================================================================
REVOKE ALL ON FUNCTION public.release_expired_holds() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.book_serial_atomic(UUID, DATE, UUID, INTEGER, INTEGER, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.review_payment(UUID, UUID, BOOLEAN, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.cancel_appointment_atomic(UUID, TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.complete_appointment_atomic(UUID) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.mark_no_show_atomic(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.release_expired_holds() TO service_role;
GRANT EXECUTE ON FUNCTION public.book_serial_atomic(UUID, DATE, UUID, INTEGER, INTEGER, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.review_payment(UUID, UUID, BOOLEAN, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.cancel_appointment_atomic(UUID, TEXT, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.complete_appointment_atomic(UUID) TO service_role;
GRANT EXECUTE ON FUNCTION public.mark_no_show_atomic(UUID) TO service_role;

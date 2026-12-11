-- MediMatch AI — Migration 00022: Chamber Assistants, the Day's Status, Call Order and Chat
--
--   * doctor_assistants: a doctor invites an assistant by Gmail. The invite is claimed when that
--     person signs in, and the doctor can remove it at any time
--   * chamber_days: one row per doctor per date. The doctor's status (in chamber, on break, away),
--     when they are back, how late they are running, and the last serial given that day
--   * appointments.queue_position: the order serials are called. A serial number never changes,
--     because it is what the patient was told; only the order does
--   * desk_threads and desk_messages: chat between a patient and a doctor's chamber desk
--
-- Assistants manage the schedule only. They never read medical records or payments.

-- ==============================================================================
-- 1. Assistants
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.doctor_assistants (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    doctor_id UUID NOT NULL REFERENCES public.doctor_profiles(id) ON DELETE CASCADE,
    email TEXT NOT NULL CHECK (email = lower(email) AND email ~ '^[^@\s]+@[^@\s]+\.[^@\s]+$'),
    assistant_id UUID REFERENCES public.profiles(id) ON DELETE CASCADE,
    status TEXT NOT NULL DEFAULT 'invited' CHECK (status IN ('invited', 'active')),
    invited_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    joined_at TIMESTAMPTZ,
    CONSTRAINT one_invite_an_email UNIQUE (doctor_id, email),
    CONSTRAINT active_has_account CHECK ((status = 'active') = (assistant_id IS NOT NULL))
);
CREATE INDEX IF NOT EXISTS idx_doctor_assistants_email ON public.doctor_assistants (email) WHERE status = 'invited';
CREATE INDEX IF NOT EXISTS idx_doctor_assistants_assistant ON public.doctor_assistants (assistant_id) WHERE status = 'active';

-- True when the signed-in user may run this doctor's chamber: the doctor or an active assistant
CREATE OR REPLACE FUNCTION public.runs_chamber(p_doctor_id UUID)
RETURNS BOOLEAN
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
    SELECT EXISTS (SELECT 1 FROM public.doctor_profiles WHERE id = p_doctor_id AND user_id = auth.uid())
        OR EXISTS (
            SELECT 1 FROM public.doctor_assistants
            WHERE doctor_id = p_doctor_id AND assistant_id = auth.uid() AND status = 'active'
        );
$$;

-- Finds an account by its sign-in email, so an invite to someone already signed up links at once
CREATE OR REPLACE FUNCTION public.user_id_by_email(p_email TEXT)
RETURNS UUID
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, auth
AS $$
    SELECT id FROM auth.users WHERE lower(email) = lower(p_email) LIMIT 1;
$$;

-- ==============================================================================
-- 2. The Chamber Day
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.chamber_days (
    doctor_id UUID NOT NULL REFERENCES public.doctor_profiles(id) ON DELETE CASCADE,
    day DATE NOT NULL,
    status TEXT NOT NULL DEFAULT 'not_started'
        CHECK (status IN ('not_started', 'in_chamber', 'on_break', 'away', 'done')),
    back_at TIMESTAMPTZ,
    delay_minutes INTEGER NOT NULL DEFAULT 0 CHECK (delay_minutes BETWEEN 0 AND 600),
    note TEXT CHECK (char_length(note) <= 200),
    -- Serials are counted here, so a number moved to another day is still never given again
    last_serial INTEGER NOT NULL DEFAULT 0 CHECK (last_serial >= 0),
    updated_by UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    PRIMARY KEY (doctor_id, day)
);

DROP TRIGGER IF EXISTS tr_chamber_days_updated_at ON public.chamber_days;
CREATE TRIGGER tr_chamber_days_updated_at
    BEFORE UPDATE ON public.chamber_days
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- Days already used keep counting from their highest serial
INSERT INTO public.chamber_days (doctor_id, day, last_serial)
SELECT doctor_id, visit_date, max(serial_no)
FROM public.appointments
WHERE visit_date IS NOT NULL AND serial_no IS NOT NULL
GROUP BY doctor_id, visit_date
ON CONFLICT (doctor_id, day) DO UPDATE SET last_serial = GREATEST(chamber_days.last_serial, EXCLUDED.last_serial);

-- ==============================================================================
-- 3. Call Order
-- ==============================================================================
ALTER TABLE public.appointments ADD COLUMN IF NOT EXISTS queue_position INTEGER;
UPDATE public.appointments SET queue_position = serial_no WHERE queue_position IS NULL AND serial_no IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_appointments_queue ON public.appointments (doctor_id, visit_date, queue_position);

-- Hands out the next serial for a doctor's day. The caller holds the day's sitting lock
CREATE OR REPLACE FUNCTION public.take_next_serial(p_doctor_id UUID, p_day DATE)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_serial INTEGER;
BEGIN
    INSERT INTO public.chamber_days (doctor_id, day, last_serial)
    VALUES (
        p_doctor_id, p_day,
        COALESCE((SELECT max(serial_no) FROM public.appointments WHERE doctor_id = p_doctor_id AND visit_date = p_day), 0) + 1
    )
    ON CONFLICT (doctor_id, day) DO UPDATE
        SET last_serial = GREATEST(
            chamber_days.last_serial,
            COALESCE((SELECT max(serial_no) FROM public.appointments WHERE doctor_id = p_doctor_id AND visit_date = p_day), 0)
        ) + 1
    RETURNING last_serial INTO v_serial;
    RETURN v_serial;
END;
$$;

-- The end of a day's call order
CREATE OR REPLACE FUNCTION public.last_queue_position(p_doctor_id UUID, p_day DATE)
RETURNS INTEGER
LANGUAGE sql
STABLE
SET search_path = public
AS $$
    SELECT COALESCE(max(queue_position), 0) FROM public.appointments
    WHERE doctor_id = p_doctor_id AND visit_date = p_day;
$$;

-- Taking a serial, as in 00020, now counting serials on the day and joining the end of the queue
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

    v_serial := public.take_next_serial(p_doctor_id, p_visit_date);
    v_turn := v_session_start + make_interval(mins => v_taken * v_schedule.minutes_per_patient);

    INSERT INTO public.appointments (
        patient_id, doctor_id, status, visit_date, serial_no, queue_position, session_start,
        scheduled_start, scheduled_end, deposit_bdt, hold_expires_at
    )
    VALUES (
        p_patient_id, p_doctor_id, 'pending_payment', p_visit_date, v_serial,
        public.last_queue_position(p_doctor_id, p_visit_date) + 1, v_session_start,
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

-- Moves a serial up or down the call order, or to the end for someone who came late
CREATE OR REPLACE FUNCTION public.move_in_queue(p_appointment_id UUID, p_direction TEXT)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_row RECORD;
    v_other RECORD;
BEGIN
    SELECT * INTO v_row FROM public.appointments WHERE id = p_appointment_id;
    IF NOT FOUND OR v_row.visit_date IS NULL THEN
        RETURN jsonb_build_object('success', false, 'error', 'Appointment not found', 'code', 404);
    END IF;
    IF v_row.status NOT IN ('pending_payment', 'booked') THEN
        RETURN jsonb_build_object('success', false, 'error', 'Only a serial still waiting can be moved', 'code', 400);
    END IF;

    -- One change to a day's order at a time
    PERFORM pg_advisory_xact_lock(hashtextextended(v_row.doctor_id::text || v_row.visit_date::text, 1));
    SELECT * INTO v_row FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;

    IF p_direction = 'end' THEN
        UPDATE public.appointments
        SET queue_position = public.last_queue_position(v_row.doctor_id, v_row.visit_date) + 1
        WHERE id = p_appointment_id;
        RETURN jsonb_build_object('success', true);
    END IF;

    SELECT * INTO v_other FROM public.appointments
    WHERE doctor_id = v_row.doctor_id AND visit_date = v_row.visit_date
      AND status IN ('pending_payment', 'booked') AND id <> v_row.id
      AND CASE WHEN p_direction = 'up' THEN queue_position < v_row.queue_position
               ELSE queue_position > v_row.queue_position END
    ORDER BY CASE WHEN p_direction = 'up' THEN -queue_position ELSE queue_position END
    LIMIT 1
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'This serial is already at the ' || CASE WHEN p_direction = 'up' THEN 'front' ELSE 'back' END, 'code', 400);
    END IF;

    UPDATE public.appointments SET queue_position = v_other.queue_position WHERE id = v_row.id;
    UPDATE public.appointments SET queue_position = v_row.queue_position WHERE id = v_other.id;
    RETURN jsonb_build_object('success', true);
END;
$$;

-- Moves a waiting serial to another day the doctor sits. The appointment and its deposit carry
-- over; the patient gets the next serial on the new day
CREATE OR REPLACE FUNCTION public.move_to_day(p_appointment_id UUID, p_new_date DATE, p_max_days_ahead INTEGER)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
    v_row RECORD;
    v_schedule RECORD;
    v_session_start TIMESTAMPTZ;
    v_today DATE := (now() AT TIME ZONE 'Asia/Dhaka')::date;
    v_taken INTEGER;
    v_serial INTEGER;
    v_turn TIMESTAMPTZ;
BEGIN
    SELECT * INTO v_row FROM public.appointments WHERE id = p_appointment_id FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'Appointment not found', 'code', 404);
    END IF;
    IF v_row.status NOT IN ('pending_payment', 'booked') THEN
        RETURN jsonb_build_object('success', false, 'error', 'Only a serial still waiting can be moved', 'code', 400);
    END IF;
    IF p_new_date = v_row.visit_date THEN
        RETURN jsonb_build_object('success', false, 'error', 'The serial is already on that day', 'code', 400);
    END IF;
    IF p_new_date < v_today OR p_new_date > v_today + p_max_days_ahead THEN
        RETURN jsonb_build_object('success', false, 'error', 'Choose a day in the next ' || p_max_days_ahead || ' days.', 'code', 400);
    END IF;

    SELECT * INTO v_schedule FROM public.chamber_schedules
    WHERE doctor_id = v_row.doctor_id AND weekday = extract(dow FROM p_new_date)::int
    FOR UPDATE;
    IF NOT FOUND THEN
        RETURN jsonb_build_object('success', false, 'error', 'The doctor does not sit on that day.', 'code', 400);
    END IF;
    IF EXISTS (SELECT 1 FROM public.chamber_closures WHERE doctor_id = v_row.doctor_id AND closed_on = p_new_date) THEN
        RETURN jsonb_build_object('success', false, 'error', 'The doctor is not sitting on that day.', 'code', 409);
    END IF;
    v_session_start := (p_new_date + v_schedule.start_time) AT TIME ZONE 'Asia/Dhaka';
    IF v_session_start <= now() THEN
        RETURN jsonb_build_object('success', false, 'error', 'The chamber has already opened that day. Choose another day.', 'code', 400);
    END IF;
    IF EXISTS (
        SELECT 1 FROM public.appointments
        WHERE patient_id = v_row.patient_id AND doctor_id = v_row.doctor_id AND visit_date = p_new_date
          AND status IN ('pending_payment', 'booked')
    ) THEN
        RETURN jsonb_build_object('success', false, 'error', 'The patient already has a serial with this doctor that day.', 'code', 409);
    END IF;

    SELECT count(*) INTO v_taken FROM public.appointments
    WHERE doctor_id = v_row.doctor_id AND visit_date = p_new_date AND status <> 'cancelled';
    IF v_taken >= v_schedule.max_serials THEN
        RETURN jsonb_build_object('success', false, 'error', 'All serials for that day are taken.', 'code', 409);
    END IF;

    -- The old day keeps counting from its own last serial, so the old number is never reused
    INSERT INTO public.chamber_days (doctor_id, day, last_serial)
    VALUES (v_row.doctor_id, v_row.visit_date, v_row.serial_no)
    ON CONFLICT (doctor_id, day) DO UPDATE SET last_serial = GREATEST(chamber_days.last_serial, EXCLUDED.last_serial);

    v_serial := public.take_next_serial(v_row.doctor_id, p_new_date);
    v_turn := v_session_start + make_interval(mins => v_taken * v_schedule.minutes_per_patient);

    UPDATE public.appointments
    SET visit_date = p_new_date, serial_no = v_serial, session_start = v_session_start,
        queue_position = public.last_queue_position(v_row.doctor_id, p_new_date) + 1,
        scheduled_start = v_turn, scheduled_end = v_turn + make_interval(mins => v_schedule.minutes_per_patient)
    WHERE id = p_appointment_id;

    RETURN jsonb_build_object(
        'success', true, 'serial_no', v_serial,
        'old_date', v_row.visit_date, 'old_serial', v_row.serial_no
    );
END;
$$;

-- ==============================================================================
-- 4. Chat Between a Patient and a Doctor's Chamber Desk
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.desk_threads (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    doctor_id UUID NOT NULL REFERENCES public.doctor_profiles(id) ON DELETE CASCADE,
    patient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    last_message_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    patient_read_at TIMESTAMPTZ,
    desk_read_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT one_thread_a_pair UNIQUE (doctor_id, patient_id)
);
CREATE INDEX IF NOT EXISTS idx_desk_threads_doctor ON public.desk_threads (doctor_id, last_message_at DESC);
CREATE INDEX IF NOT EXISTS idx_desk_threads_patient ON public.desk_threads (patient_id, last_message_at DESC);

CREATE TABLE IF NOT EXISTS public.desk_messages (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    thread_id UUID NOT NULL REFERENCES public.desk_threads(id) ON DELETE CASCADE,
    sender_id UUID REFERENCES public.profiles(id) ON DELETE SET NULL,
    -- 'notice' is written by MediMatch when the chamber changes the patient's visit
    sender_role TEXT NOT NULL CHECK (sender_role IN ('patient', 'assistant', 'doctor', 'notice')),
    body TEXT NOT NULL CHECK (char_length(body) BETWEEN 1 AND 2000),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS idx_desk_messages_thread ON public.desk_messages (thread_id, created_at);

CREATE OR REPLACE FUNCTION public.touch_desk_thread()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
    UPDATE public.desk_threads SET last_message_at = NEW.created_at WHERE id = NEW.thread_id;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS tr_desk_messages_touch ON public.desk_messages;
CREATE TRIGGER tr_desk_messages_touch
    AFTER INSERT ON public.desk_messages
    FOR EACH ROW EXECUTE FUNCTION public.touch_desk_thread();

-- ==============================================================================
-- 5. Row-Level Security. Clients read; only the API writes
-- ==============================================================================
ALTER TABLE public.doctor_assistants ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.chamber_days ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.desk_threads ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.desk_messages ENABLE ROW LEVEL SECURITY;
REVOKE INSERT, UPDATE, DELETE ON public.doctor_assistants FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.chamber_days FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.desk_threads FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.desk_messages FROM anon, authenticated;

DROP POLICY IF EXISTS "doctor_assistants_read" ON public.doctor_assistants;
CREATE POLICY "doctor_assistants_read" ON public.doctor_assistants
    FOR SELECT USING (
        assistant_id = auth.uid()
        OR EXISTS (SELECT 1 FROM public.doctor_profiles dp WHERE dp.id = doctor_assistants.doctor_id AND dp.user_id = auth.uid())
        OR public.is_admin()
    );

-- Whether a doctor is in, on break or running late is public for approved doctors
DROP POLICY IF EXISTS "chamber_days_read" ON public.chamber_days;
CREATE POLICY "chamber_days_read" ON public.chamber_days
    FOR SELECT USING (
        public.runs_chamber(doctor_id)
        OR EXISTS (SELECT 1 FROM public.doctor_profiles dp WHERE dp.id = chamber_days.doctor_id AND dp.verification_status = 'approved')
        OR public.is_admin()
    );

DROP POLICY IF EXISTS "desk_threads_read" ON public.desk_threads;
CREATE POLICY "desk_threads_read" ON public.desk_threads
    FOR SELECT USING (patient_id = auth.uid() OR public.runs_chamber(doctor_id));

DROP POLICY IF EXISTS "desk_messages_read" ON public.desk_messages;
CREATE POLICY "desk_messages_read" ON public.desk_messages
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.desk_threads t
            WHERE t.id = desk_messages.thread_id
              AND (t.patient_id = auth.uid() OR public.runs_chamber(t.doctor_id))
        )
    );

-- Assistants see the appointments of the chambers they run, for scheduling. Medical records,
-- notes, reports and payments keep their own policies, which assistants are not part of
DROP POLICY IF EXISTS "appointments_read_assistant" ON public.appointments;
CREATE POLICY "appointments_read_assistant" ON public.appointments
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.doctor_assistants a
            WHERE a.doctor_id = appointments.doctor_id AND a.assistant_id = auth.uid() AND a.status = 'active'
        )
    );

-- ==============================================================================
-- 6. Only the API's service role may call these
-- ==============================================================================
REVOKE ALL ON FUNCTION public.user_id_by_email(TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.take_next_serial(UUID, DATE) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.book_serial_atomic(UUID, DATE, UUID, INTEGER, INTEGER, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.move_in_queue(UUID, TEXT) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.move_to_day(UUID, DATE, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.user_id_by_email(TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.take_next_serial(UUID, DATE) TO service_role;
GRANT EXECUTE ON FUNCTION public.book_serial_atomic(UUID, DATE, UUID, INTEGER, INTEGER, INTEGER, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.move_in_queue(UUID, TEXT) TO service_role;
GRANT EXECUTE ON FUNCTION public.move_to_day(UUID, DATE, INTEGER) TO service_role;
GRANT EXECUTE ON FUNCTION public.runs_chamber(UUID) TO anon, authenticated, service_role;

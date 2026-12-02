-- MediMatch AI — Migration 00018: Medical Records
-- Doctors write prescriptions, test orders and feedback for their own patients and send them.
-- Patients read what was sent and upload test reports back.
--
-- Rules the database keeps, whatever the API does:
--   * A doctor writes only for a patient with a booked or completed visit with them
--   * A sent record never changes. A mistake is fixed by a correction that replaces it
--   * A patient sees only records sent to them, never drafts or the doctor's private notes

-- ==============================================================================
-- 1. Records
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.medical_records (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    doctor_id UUID NOT NULL REFERENCES public.doctor_profiles(id) ON DELETE CASCADE,
    patient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    appointment_id UUID REFERENCES public.appointments(id) ON DELETE SET NULL,
    -- What the doctor found, in words for the patient
    diagnosis TEXT CHECK (char_length(diagnosis) <= 2000),
    -- [{name, dose, frequency, duration, instructions}]
    medicines JSONB NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(medicines) = 'array'),
    -- [{name, note}]
    tests JSONB NOT NULL DEFAULT '[]'::jsonb CHECK (jsonb_typeof(tests) = 'array'),
    advice TEXT CHECK (char_length(advice) <= 4000),
    follow_up_date DATE,
    status TEXT NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'sent')),
    sent_at TIMESTAMPTZ,
    read_at TIMESTAMPTZ,
    replaces_id UUID REFERENCES public.medical_records(id) ON DELETE SET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT record_sent_has_time CHECK ((status = 'sent') = (sent_at IS NOT NULL)),
    CONSTRAINT record_read_after_sent CHECK (read_at IS NULL OR status = 'sent'),
    CONSTRAINT record_not_own_replacement CHECK (replaces_id IS NULL OR replaces_id <> id)
);

CREATE INDEX IF NOT EXISTS idx_medical_records_patient
    ON public.medical_records (patient_id, sent_at DESC) WHERE status = 'sent';
CREATE INDEX IF NOT EXISTS idx_medical_records_doctor_patient
    ON public.medical_records (doctor_id, patient_id, created_at DESC);
-- A record is corrected once. A wrong correction is itself corrected
CREATE UNIQUE INDEX IF NOT EXISTS idx_medical_records_one_correction
    ON public.medical_records (replaces_id) WHERE replaces_id IS NOT NULL;

DROP TRIGGER IF EXISTS tr_medical_records_updated_at ON public.medical_records;
CREATE TRIGGER tr_medical_records_updated_at
    BEFORE UPDATE ON public.medical_records
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ==============================================================================
-- 2. Guards
-- ==============================================================================
CREATE OR REPLACE FUNCTION public.guard_medical_record()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
DECLARE
    v_original public.medical_records%ROWTYPE;
BEGIN
    -- Removing a whole account or visit cascades here from the parent row, which is allowed.
    -- Every other change comes straight at this table and is checked
    IF pg_trigger_depth() > 1 AND TG_OP <> 'INSERT' THEN
        RETURN CASE WHEN TG_OP = 'DELETE' THEN OLD ELSE NEW END;
    END IF;

    IF TG_OP = 'DELETE' THEN
        IF OLD.status = 'sent' THEN
            RAISE EXCEPTION 'A sent record cannot be deleted' USING ERRCODE = 'P0001';
        END IF;
        RETURN OLD;
    END IF;

    IF TG_OP = 'UPDATE' AND OLD.status = 'sent' THEN
        -- Only the moment the patient opened it may be added
        IF NEW.doctor_id IS DISTINCT FROM OLD.doctor_id
            OR NEW.patient_id IS DISTINCT FROM OLD.patient_id
            OR NEW.appointment_id IS DISTINCT FROM OLD.appointment_id
            OR NEW.diagnosis IS DISTINCT FROM OLD.diagnosis
            OR NEW.medicines IS DISTINCT FROM OLD.medicines
            OR NEW.tests IS DISTINCT FROM OLD.tests
            OR NEW.advice IS DISTINCT FROM OLD.advice
            OR NEW.follow_up_date IS DISTINCT FROM OLD.follow_up_date
            OR NEW.status IS DISTINCT FROM OLD.status
            OR NEW.sent_at IS DISTINCT FROM OLD.sent_at
            OR NEW.replaces_id IS DISTINCT FROM OLD.replaces_id
            OR (OLD.read_at IS NOT NULL AND NEW.read_at IS DISTINCT FROM OLD.read_at)
        THEN
            RAISE EXCEPTION 'A sent record cannot be changed. Send a correction instead'
                USING ERRCODE = 'P0001';
        END IF;
        RETURN NEW;
    END IF;

    IF TG_OP = 'UPDATE' AND (
        NEW.doctor_id IS DISTINCT FROM OLD.doctor_id
        OR NEW.patient_id IS DISTINCT FROM OLD.patient_id
        OR NEW.replaces_id IS DISTINCT FROM OLD.replaces_id
    ) THEN
        RAISE EXCEPTION 'A record keeps its doctor, patient and the record it corrects'
            USING ERRCODE = 'P0001';
    END IF;

    IF TG_OP = 'INSERT' THEN
        IF NOT EXISTS (
            SELECT 1 FROM public.appointments a
            WHERE a.doctor_id = NEW.doctor_id
              AND a.patient_id = NEW.patient_id
              AND a.status IN ('booked', 'completed')
        ) THEN
            RAISE EXCEPTION 'This patient has no visit with this doctor' USING ERRCODE = 'P0001';
        END IF;

        IF NEW.replaces_id IS NOT NULL THEN
            SELECT * INTO v_original FROM public.medical_records WHERE id = NEW.replaces_id;
            IF NOT FOUND OR v_original.status <> 'sent'
                OR v_original.doctor_id <> NEW.doctor_id
                OR v_original.patient_id <> NEW.patient_id
            THEN
                RAISE EXCEPTION 'Only a sent record of the same doctor and patient can be corrected'
                    USING ERRCODE = 'P0001';
            END IF;
        END IF;
    END IF;

    IF NEW.appointment_id IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM public.appointments a
        WHERE a.id = NEW.appointment_id
          AND a.doctor_id = NEW.doctor_id
          AND a.patient_id = NEW.patient_id
    ) THEN
        RAISE EXCEPTION 'The visit belongs to another doctor or patient' USING ERRCODE = 'P0001';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS tr_medical_records_guard ON public.medical_records;
CREATE TRIGGER tr_medical_records_guard
    BEFORE INSERT OR UPDATE OR DELETE ON public.medical_records
    FOR EACH ROW EXECUTE FUNCTION public.guard_medical_record();

-- ==============================================================================
-- 3. The doctor's private notes, kept apart so no patient policy can ever reach them
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.medical_record_notes (
    record_id UUID PRIMARY KEY REFERENCES public.medical_records(id) ON DELETE CASCADE,
    note TEXT NOT NULL CHECK (char_length(note) BETWEEN 1 AND 4000),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

DROP TRIGGER IF EXISTS tr_medical_record_notes_updated_at ON public.medical_record_notes;
CREATE TRIGGER tr_medical_record_notes_updated_at
    BEFORE UPDATE ON public.medical_record_notes
    FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();

-- ==============================================================================
-- 4. Test reports the patient uploads back
-- ==============================================================================
CREATE TABLE IF NOT EXISTS public.test_reports (
    id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
    record_id UUID NOT NULL REFERENCES public.medical_records(id) ON DELETE CASCADE,
    patient_id UUID NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
    file_path TEXT NOT NULL UNIQUE,
    file_name TEXT NOT NULL CHECK (char_length(file_name) BETWEEN 1 AND 200),
    content_type TEXT NOT NULL,
    note TEXT CHECK (char_length(note) <= 500),
    seen_at TIMESTAMPTZ,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_test_reports_record ON public.test_reports (record_id, created_at);

CREATE OR REPLACE FUNCTION public.guard_test_report()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public
AS $$
BEGIN
    IF NOT EXISTS (
        SELECT 1 FROM public.medical_records r
        WHERE r.id = NEW.record_id AND r.patient_id = NEW.patient_id AND r.status = 'sent'
    ) THEN
        RAISE EXCEPTION 'Reports go only on a record sent to this patient' USING ERRCODE = 'P0001';
    END IF;
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS tr_test_reports_guard ON public.test_reports;
CREATE TRIGGER tr_test_reports_guard
    BEFORE INSERT ON public.test_reports
    FOR EACH ROW EXECUTE FUNCTION public.guard_test_report();

-- ==============================================================================
-- 5. Row-Level Security. Clients read; only the API writes
-- ==============================================================================
ALTER TABLE public.medical_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.medical_record_notes ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.test_reports ENABLE ROW LEVEL SECURITY;

REVOKE INSERT, UPDATE, DELETE ON public.medical_records FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.medical_record_notes FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.test_reports FROM anon, authenticated;

DROP POLICY IF EXISTS "medical_records_read" ON public.medical_records;
CREATE POLICY "medical_records_read" ON public.medical_records
    FOR SELECT USING (
        (patient_id = auth.uid() AND status = 'sent')
        OR EXISTS (
            SELECT 1 FROM public.doctor_profiles dp
            WHERE dp.id = medical_records.doctor_id AND dp.user_id = auth.uid()
        )
    );

DROP POLICY IF EXISTS "medical_record_notes_read_doctor" ON public.medical_record_notes;
CREATE POLICY "medical_record_notes_read_doctor" ON public.medical_record_notes
    FOR SELECT USING (
        EXISTS (
            SELECT 1 FROM public.medical_records r
            JOIN public.doctor_profiles dp ON dp.id = r.doctor_id
            WHERE r.id = medical_record_notes.record_id AND dp.user_id = auth.uid()
        )
    );

DROP POLICY IF EXISTS "test_reports_read" ON public.test_reports;
CREATE POLICY "test_reports_read" ON public.test_reports
    FOR SELECT USING (
        patient_id = auth.uid()
        OR EXISTS (
            SELECT 1 FROM public.medical_records r
            JOIN public.doctor_profiles dp ON dp.id = r.doctor_id
            WHERE r.id = test_reports.record_id AND dp.user_id = auth.uid()
        )
    );

-- ==============================================================================
-- 6. Private storage for report files
-- ==============================================================================
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM information_schema.schemata WHERE schema_name = 'storage') THEN
        INSERT INTO storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
        VALUES (
            'test-reports',
            'test-reports',
            false,
            10485760,
            ARRAY['image/png', 'image/jpeg', 'image/webp', 'application/pdf']
        )
        ON CONFLICT (id) DO UPDATE SET public = false;
    END IF;
END $$;

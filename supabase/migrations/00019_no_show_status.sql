-- MediMatch AI — Migration 00019: A patient who did not come
-- On its own, because Postgres cannot use a new enum value in the transaction that adds it.
ALTER TYPE public.appointment_status ADD VALUE IF NOT EXISTS 'no_show' AFTER 'completed';

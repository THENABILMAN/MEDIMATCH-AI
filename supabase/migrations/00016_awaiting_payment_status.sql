-- MediMatch AI — Migration 00016: Appointments Waiting for a Deposit
-- A booking now holds the time until the patient's bKash or Nagad deposit is checked. The new
-- value is added on its own, because Postgres cannot use a new enum value in the transaction
-- that adds it. Migration 00017 uses it.

ALTER TYPE public.appointment_status ADD VALUE IF NOT EXISTS 'pending_payment' BEFORE 'booked';

-- MediMatch AI — Migration 00021: The chamber assistant account type
-- On its own, because Postgres cannot use a new enum value in the transaction that adds it.
ALTER TYPE public.user_role ADD VALUE IF NOT EXISTS 'assistant' AFTER 'doctor';

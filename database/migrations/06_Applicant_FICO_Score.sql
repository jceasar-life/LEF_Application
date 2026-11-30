-- Add an OPTIONAL applicant-reported FICO score to application_details.
-- Run once in a Supabase STAGING SQL Editor after the existing ten-table schema.
-- Changes no existing data, disclosure rules, scoring matrices, or submission RPCs.
-- The existing row-level security policies MUST still be tested in staging:
-- only the application owner may save a DRAFT; authorized staff may read it.
BEGIN;

DO $$
BEGIN
  IF to_regclass('public.application_details') IS NULL THEN
    RAISE EXCEPTION 'application_details is missing. Install/verify the existing database schema first.';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'application_details'
      AND c.relrowsecurity
  ) THEN
    RAISE EXCEPTION 'application_details must have row-level security enabled before granting FICO access.';
  END IF;
END $$;

ALTER TABLE public.application_details
  ADD COLUMN IF NOT EXISTS fico_score smallint
  CHECK (fico_score BETWEEN 300 AND 850);

-- Existing application_details RLS remains in force; this migration creates no
-- new RLS policies and does not grant access to risk_evaluations or staff roles.
-- Column grants support installations with column-specific INSERT/UPDATE grants.
GRANT SELECT (fico_score), INSERT (fico_score), UPDATE (fico_score)
  ON public.application_details TO authenticated;

COMMIT;

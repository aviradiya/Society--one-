-- DigiNest: each society chooses what its homes are called (Flat, Bungalow, House, Row-House
-- or any word the Society Admin types). The app shows this word instead of a fixed "Flat".
-- Additive only: three nullable columns, safe to run more than once on the live database.
-- Empty values mean "Flat" / "ફ્લેટ" (the app's default).
BEGIN;
ALTER TABLE societies
  ADD COLUMN IF NOT EXISTS unit_type varchar(20),
  ADD COLUMN IF NOT EXISTS unit_label_gu varchar(40),
  ADD COLUMN IF NOT EXISTS unit_label_en varchar(40);

ALTER TABLE societies DROP CONSTRAINT IF EXISTS societies_unit_type_check;
ALTER TABLE societies
  ADD CONSTRAINT societies_unit_type_check
  CHECK (unit_type IS NULL OR unit_type IN ('FLAT','BUNGALOW','HOUSE','ROW_HOUSE','CUSTOM'));
-- Allow the restricted API login to request only this idempotent schema check/update.
-- The function runs with its schema-owner privileges; society_app receives no DDL grants.
CREATE OR REPLACE FUNCTION public.ensure_society_unit_label_schema()
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $migration$
BEGIN
  ALTER TABLE public.societies
    ADD COLUMN IF NOT EXISTS unit_type varchar(20),
    ADD COLUMN IF NOT EXISTS unit_label_gu varchar(40),
    ADD COLUMN IF NOT EXISTS unit_label_en varchar(40);

  IF NOT EXISTS (
    SELECT 1 FROM pg_catalog.pg_constraint
    WHERE conname = 'societies_unit_type_check'
      AND conrelid = 'public.societies'::regclass
  ) THEN
    ALTER TABLE public.societies
      ADD CONSTRAINT societies_unit_type_check
      CHECK (unit_type IS NULL OR unit_type IN ('FLAT','BUNGALOW','HOUSE','ROW_HOUSE','CUSTOM'));
  END IF;
END;
$migration$;

REVOKE ALL ON FUNCTION public.ensure_society_unit_label_schema() FROM PUBLIC;
DO $grant$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_catalog.pg_roles WHERE rolname = 'society_app') THEN
    GRANT EXECUTE ON FUNCTION public.ensure_society_unit_label_schema() TO society_app;
  END IF;
END;
$grant$;

COMMIT;

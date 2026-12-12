-- DigiNest: each society chooses what its homes are called (Flat, Bungalow, House, Row-House
-- or any word the Society Admin types). The app shows this word instead of a fixed "Flat".
-- Additive only: three nullable columns, safe to run more than once on the live database.
-- Empty values mean "House" / "મકાન" (the app's default).
BEGIN;
ALTER TABLE societies
  ADD COLUMN IF NOT EXISTS unit_type varchar(20),
  ADD COLUMN IF NOT EXISTS unit_label_gu varchar(40),
  ADD COLUMN IF NOT EXISTS unit_label_en varchar(40);

ALTER TABLE societies DROP CONSTRAINT IF EXISTS societies_unit_type_check;
ALTER TABLE societies
  ADD CONSTRAINT societies_unit_type_check
  CHECK (unit_type IS NULL OR unit_type IN ('FLAT','BUNGALOW','HOUSE','ROW_HOUSE','CUSTOM'));
COMMIT;

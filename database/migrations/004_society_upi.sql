-- Society One: the society's own UPI ID for direct maintenance payments (no payment gateway).
-- Residents pay straight to this UPI ID from any UPI app, then submit the UTR;
-- the Society Admin verifies it against the bank statement.
-- Additive and safe to re-run on an existing database.
BEGIN;
ALTER TABLE societies
  ADD COLUMN IF NOT EXISTS upi_id varchar(256),
  ADD COLUMN IF NOT EXISTS upi_payee_name varchar(100);

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint
    WHERE conname = 'societies_upi_id_format'
      AND conrelid = 'societies'::regclass
  ) THEN
    ALTER TABLE societies
      ADD CONSTRAINT societies_upi_id_format
      CHECK (upi_id IS NULL OR upi_id ~ '^[A-Za-z0-9._-]{2,256}@[A-Za-z][A-Za-z0-9]{1,63}$');
  END IF;
END $$;
COMMIT;

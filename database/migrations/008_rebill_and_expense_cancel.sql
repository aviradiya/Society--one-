-- Society One: let a cancelled bill be issued again, and let a wrong expense be cancelled.
-- 1. "One bill per flat per month" now ignores cancelled (void) bills, so after cancelling a wrong
--    bill the office can generate that month again. Cancelled bills stay in the database as history.
-- 2. Expenses get cancelled_at / cancelled_by / cancel_reason. A cancelled expense stays for the
--    audit trail but no longer counts in lists and reports. (The API role may not remove rows.)
-- Additive and safe to run more than once. No data is removed.
BEGIN;
CREATE UNIQUE INDEX IF NOT EXISTS uq_invoices_unit_period_live
  ON invoices(society_id, unit_id, billing_period) WHERE status <> 'void';
ALTER TABLE invoices DROP CONSTRAINT IF EXISTS invoices_society_id_unit_id_billing_period_key;

ALTER TABLE expenses ADD COLUMN IF NOT EXISTS cancelled_at timestamptz;
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS cancelled_by uuid REFERENCES users(id);
ALTER TABLE expenses ADD COLUMN IF NOT EXISTS cancel_reason varchar(300);
COMMIT;

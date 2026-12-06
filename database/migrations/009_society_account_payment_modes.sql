-- Society accounts: record how each expense was paid and its UPI reference.
ALTER TABLE expenses
  ADD COLUMN IF NOT EXISTS payment_method varchar(20) NOT NULL DEFAULT 'cash'
    CHECK (payment_method IN ('cash','upi')),
  ADD COLUMN IF NOT EXISTS utr_reference varchar(100);

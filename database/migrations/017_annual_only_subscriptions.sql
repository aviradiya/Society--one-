-- DigiNest annual-only subscription lifecycle: no free-trial state.
BEGIN;
ALTER TABLE societies ALTER COLUMN subscription_status SET DEFAULT 'PENDING_ACTIVATION';
ALTER TABLE societies DROP CONSTRAINT IF EXISTS societies_subscription_status_check;
ALTER TABLE societies
  ADD CONSTRAINT societies_subscription_status_check
  CHECK (subscription_status IN ('PENDING_ACTIVATION','ACTIVE','PAUSED','EXPIRED'));
UPDATE societies
SET subscription_status = 'PENDING_ACTIVATION', trial_ends_at = NULL, valid_until = NULL
WHERE subscription_status = 'TRIAL';
COMMIT;

-- DigiNest self-service onboarding and subscription lifecycle.
BEGIN;
ALTER TABLE societies
  ADD COLUMN IF NOT EXISTS subscription_status varchar(20) NOT NULL DEFAULT 'TRIAL'
    CHECK (subscription_status IN ('TRIAL','ACTIVE','PAUSED','EXPIRED')),
  ADD COLUMN IF NOT EXISTS trial_ends_at timestamptz,
  ADD COLUMN IF NOT EXISTS valid_until timestamptz;

UPDATE societies
SET trial_ends_at = COALESCE(trial_ends_at, created_at + interval '30 days')
WHERE subscription_status = 'TRIAL';

CREATE INDEX IF NOT EXISTS idx_societies_subscription_status
  ON societies(subscription_status, trial_ends_at, valid_until);

COMMIT;

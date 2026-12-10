-- DigiNest subscription metadata on the primary society database.
-- Applied by the Neon migration workflow using the database owner credential.
BEGIN;
ALTER TABLE societies
  ADD COLUMN IF NOT EXISTS plan_name text NOT NULL DEFAULT 'DigiNest Annual Plan',
  ADD COLUMN IF NOT EXISTS annual_fee numeric(10,2) NOT NULL DEFAULT 3000;
ALTER TABLE societies
  ALTER COLUMN subscription_status SET DEFAULT 'PENDING_ACTIVATION';
UPDATE societies
   SET subscription_status = 'ACTIVE',
       plan_name = COALESCE(NULLIF(plan_name, ''), 'DigiNest Annual Plan'),
       annual_fee = COALESCE(annual_fee, 3000),
       valid_until = COALESCE(valid_until, now() + interval '365 days'),
       trial_ends_at = NULL
 WHERE (status = 'active' OR is_demo = true)
   AND (subscription_status IS NULL OR subscription_status = 'TRIAL'
        OR (subscription_status = 'ACTIVE' AND valid_until IS NULL)
        OR (is_demo = true AND subscription_status NOT IN ('PAUSED','EXPIRED','PENDING_ACTIVATION')));
COMMIT;

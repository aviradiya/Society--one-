-- QR-code based, single-use, date-bound pre-approved visitor passes.
BEGIN;
CREATE TABLE IF NOT EXISTS visitor_passes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
  unit_id uuid NOT NULL REFERENCES units(id) ON DELETE CASCADE,
  pass_code_hash varchar(64) NOT NULL,
  expires_at timestamptz NOT NULL,
  created_by uuid NOT NULL REFERENCES users(id),
  redeemed_at timestamptz,
  redeemed_by uuid REFERENCES users(id),
  visitor_name varchar(160),
  purpose varchar(16),
  valid_date date,
  is_pre_approved boolean NOT NULL DEFAULT false
);
ALTER TABLE visitor_passes
  ADD COLUMN IF NOT EXISTS visitor_name varchar(160),
  ADD COLUMN IF NOT EXISTS purpose varchar(16),
  ADD COLUMN IF NOT EXISTS valid_date date,
  ADD COLUMN IF NOT EXISTS is_pre_approved boolean NOT NULL DEFAULT false;
CREATE UNIQUE INDEX IF NOT EXISTS visitor_passes_society_hash_uq ON visitor_passes(society_id, pass_code_hash);
CREATE INDEX IF NOT EXISTS visitor_passes_valid_today_idx ON visitor_passes(society_id, valid_date) WHERE is_pre_approved=true AND redeemed_at IS NULL;
ALTER TABLE visitor_passes ENABLE ROW LEVEL SECURITY;
ALTER TABLE visitor_passes FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS visitor_passes_tenant_isolation ON visitor_passes;
CREATE POLICY visitor_passes_tenant_isolation ON visitor_passes
  USING (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid)
  WITH CHECK (society_id = NULLIF(current_setting('app.current_society_id', true), '')::uuid);
COMMIT;

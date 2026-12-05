-- Society One: anonymous complaints reviewed by the Society Admin (president), and
-- "complaint about a neighbour" (noise, water, parking …) against a specific flat.
--
-- * societies.allow_anonymous_complaints: each society can switch anonymous complaints off.
-- * complaints.target_unit_id: the flat the complaint is ABOUT (shown to the office).
--   The complainant's own name and flat stay hidden (005: is_anonymous, unit_id is NULL).
-- * complaints.review_status: anonymous complaints wait for the Society Admin first.
-- * unit_notices: polite message from the society office to the flat a complaint was about.
--   It never contains who complained.
-- Additive only and safe to run more than once.
BEGIN;

ALTER TABLE societies ADD COLUMN IF NOT EXISTS allow_anonymous_complaints boolean NOT NULL DEFAULT true;

ALTER TABLE complaints
  ADD COLUMN IF NOT EXISTS target_unit_id uuid,
  ADD COLUMN IF NOT EXISTS review_status varchar(20),
  ADD COLUMN IF NOT EXISTS reviewed_by uuid REFERENCES users(id),
  ADD COLUMN IF NOT EXISTS reviewed_at timestamptz,
  ADD COLUMN IF NOT EXISTS review_note varchar(300);

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'complaints_target_unit_fk') THEN
    ALTER TABLE complaints ADD CONSTRAINT complaints_target_unit_fk
      FOREIGN KEY (society_id, target_unit_id) REFERENCES units(society_id, id);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'complaints_review_status_check') THEN
    ALTER TABLE complaints ADD CONSTRAINT complaints_review_status_check
      CHECK (review_status IS NULL OR review_status IN ('pending_review', 'approved', 'rejected', 'flagged'));
  END IF;
END $$;

CREATE INDEX IF NOT EXISTS idx_complaints_anonymous_by_user
  ON complaints (society_id, created_by, created_at) WHERE is_anonymous;
CREATE INDEX IF NOT EXISTS idx_complaints_target_unit
  ON complaints (society_id, target_unit_id, created_at) WHERE target_unit_id IS NOT NULL;
CREATE INDEX IF NOT EXISTS idx_complaints_review
  ON complaints (society_id, review_status) WHERE review_status IS NOT NULL;

CREATE TABLE IF NOT EXISTS unit_notices (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  unit_id uuid NOT NULL,
  complaint_id uuid,
  category varchar(80) NOT NULL,
  message text NOT NULL,
  sent_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (society_id, unit_id) REFERENCES units(society_id, id),
  FOREIGN KEY (society_id, complaint_id) REFERENCES complaints(society_id, id)
);
CREATE INDEX IF NOT EXISTS idx_unit_notices_unit ON unit_notices (society_id, unit_id, created_at DESC);

-- Same tenant isolation as every other society table (see 002_tenant_rls.sql).
ALTER TABLE unit_notices ENABLE ROW LEVEL SECURITY;
ALTER TABLE unit_notices FORCE ROW LEVEL SECURITY;
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'unit_notices' AND policyname = 'tenant_isolation') THEN
    CREATE POLICY tenant_isolation ON unit_notices
      USING (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid)
      WITH CHECK (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid);
  END IF;
  -- New tables are not covered by the earlier GRANT ... ON ALL TABLES, so grant the API role here.
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') THEN
    GRANT SELECT, INSERT ON unit_notices TO society_app;
  END IF;
END $$;

COMMIT;

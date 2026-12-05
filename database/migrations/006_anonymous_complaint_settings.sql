-- Society One: each society decides whether residents may file anonymous complaints.
-- Default true keeps today's behaviour. Additive only, safe to run more than once.
BEGIN;
ALTER TABLE societies ADD COLUMN IF NOT EXISTS allow_anonymous_complaints boolean NOT NULL DEFAULT true;
CREATE INDEX IF NOT EXISTS idx_complaints_anonymous_by_user
  ON complaints (society_id, created_by, created_at) WHERE is_anonymous;
COMMIT;

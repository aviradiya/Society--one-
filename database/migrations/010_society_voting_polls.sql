BEGIN;
CREATE TABLE IF NOT EXISTS society_polls (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
 title varchar(180) NOT NULL, description text NOT NULL DEFAULT '', starts_at timestamptz NOT NULL DEFAULT now(),
 ends_at timestamptz NOT NULL, status varchar(16) NOT NULL DEFAULT 'open' CHECK(status IN ('open','cancelled')),
 created_by uuid NOT NULL REFERENCES users(id), created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(), CHECK(ends_at > starts_at));
CREATE INDEX IF NOT EXISTS idx_society_polls_society_dates ON society_polls(society_id,starts_at DESC,ends_at);
CREATE TABLE IF NOT EXISTS society_poll_options (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), poll_id uuid NOT NULL REFERENCES society_polls(id) ON DELETE CASCADE,
 society_id uuid NOT NULL REFERENCES societies(id) ON DELETE CASCADE, label varchar(180) NOT NULL,
 position integer NOT NULL DEFAULT 0, UNIQUE(poll_id,id), UNIQUE(poll_id,label));
CREATE TABLE IF NOT EXISTS society_poll_votes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), poll_id uuid NOT NULL REFERENCES society_polls(id) ON DELETE CASCADE,
 option_id uuid NOT NULL, society_id uuid NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
 unit_id uuid NOT NULL REFERENCES units(id), voter_id uuid NOT NULL REFERENCES users(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 CONSTRAINT fk_poll_vote_option FOREIGN KEY(poll_id,option_id) REFERENCES society_poll_options(poll_id,id) ON DELETE CASCADE,
 CONSTRAINT uq_poll_one_vote_per_unit UNIQUE(poll_id,unit_id));
CREATE INDEX IF NOT EXISTS idx_poll_votes_results ON society_poll_votes(poll_id,option_id);
-- The API login was created before these new tables existed, so its earlier
-- GRANT ON ALL TABLES did not include them. Keep this migration re-runnable.
DO $grant$
BEGIN
 IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='society_app') THEN
  GRANT SELECT, INSERT, UPDATE ON society_polls, society_poll_options, society_poll_votes TO society_app;
 END IF;
END $grant$;
COMMIT;
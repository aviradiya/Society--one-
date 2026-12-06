-- Society One: polls / voting. The office asks a question; each flat casts one vote.
-- Additive and safe to run more than once. No data is removed.
BEGIN;

CREATE TABLE IF NOT EXISTS polls (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  question varchar(200) NOT NULL,
  is_closed boolean NOT NULL DEFAULT false,
  closes_at date,
  created_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, id)
);

CREATE TABLE IF NOT EXISTS poll_options (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  poll_id uuid NOT NULL,
  label varchar(120) NOT NULL,
  position integer NOT NULL DEFAULT 0,
  UNIQUE (society_id, id),
  FOREIGN KEY (society_id, poll_id) REFERENCES polls(society_id, id)
);
CREATE INDEX IF NOT EXISTS idx_poll_options_poll ON poll_options(society_id, poll_id);

CREATE TABLE IF NOT EXISTS poll_votes (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  poll_id uuid NOT NULL,
  option_id uuid NOT NULL,
  unit_id uuid NOT NULL,
  voted_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (society_id, poll_id) REFERENCES polls(society_id, id),
  FOREIGN KEY (society_id, option_id) REFERENCES poll_options(society_id, id),
  FOREIGN KEY (society_id, unit_id) REFERENCES units(society_id, id),
  -- One vote per flat per poll.
  UNIQUE (society_id, poll_id, unit_id)
);
CREATE INDEX IF NOT EXISTS idx_poll_votes_tally ON poll_votes(society_id, poll_id, option_id);

-- Row-level security: same tenant_isolation policy as migration 002, created only when absent.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['polls','poll_options','poll_votes']
  LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = t AND policyname = 'tenant_isolation') THEN
      EXECUTE format(
        'CREATE POLICY tenant_isolation ON %I USING (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid) WITH CHECK (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid)',
        t
      );
    END IF;
  END LOOP;
END $$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') THEN
    GRANT SELECT, INSERT, UPDATE ON polls, poll_options, poll_votes TO society_app;
  END IF;
END $$;

COMMIT;

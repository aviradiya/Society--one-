-- Society One: recurring maintenance reminders (water tank cleaning, lift service, fire-safety renewal…).
-- Additive and safe to run more than once. No data is removed.
BEGIN;

CREATE TABLE IF NOT EXISTS maintenance_reminders (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  title varchar(120) NOT NULL,
  notes varchar(300),
  interval_days integer NOT NULL CHECK (interval_days BETWEEN 1 AND 3660),
  next_due date NOT NULL,
  last_done date,
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, id)
);
CREATE INDEX IF NOT EXISTS idx_reminders_due ON maintenance_reminders(society_id, next_due) WHERE is_active;

-- Row-level security: same tenant_isolation policy as migration 002, created only when absent.
DO $$
BEGIN
  EXECUTE 'ALTER TABLE maintenance_reminders ENABLE ROW LEVEL SECURITY';
  EXECUTE 'ALTER TABLE maintenance_reminders FORCE ROW LEVEL SECURITY';
  IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = 'maintenance_reminders' AND policyname = 'tenant_isolation') THEN
    EXECUTE 'CREATE POLICY tenant_isolation ON maintenance_reminders USING (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid) WITH CHECK (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid)';
  END IF;
END $$;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') THEN
    GRANT SELECT, INSERT, UPDATE ON maintenance_reminders TO society_app;
  END IF;
END $$;

COMMIT;

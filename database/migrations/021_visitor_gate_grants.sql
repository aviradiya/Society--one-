-- The API role (society_app) needs access to the gate-entry table created in 019:
-- the earlier GRANT ... ON ALL TABLES ran before that table existed. Re-runnable, additive.
BEGIN;
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') THEN
    GRANT SELECT, INSERT, UPDATE ON TABLE visitor_entries TO society_app;
  END IF;
END $$;
COMMIT;

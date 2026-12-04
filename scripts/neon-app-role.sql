-- Society One: least-privilege login for the running API.
-- society_app must not bypass row-level security, create roles/databases or own tables.
-- Safe to re-run; refuses to continue if an existing role is still a superuser.
-- Expects psql variable :app_password (never echoed).
\set ON_ERROR_STOP on
\set QUIET on

SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') AS role_exists \gset
\if :role_exists
  SELECT format('ALTER ROLE society_app LOGIN PASSWORD %L NOBYPASSRLS NOCREATEDB NOCREATEROLE', :'app_password') \gexec
\else
  SELECT format('CREATE ROLE society_app LOGIN PASSWORD %L NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION CONNECTION LIMIT 50', :'app_password') \gexec
\endif

DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_roles
    WHERE rolname = 'society_app'
      AND (rolsuper OR rolbypassrls OR rolcreatedb OR rolcreaterole)
  ) THEN
    RAISE EXCEPTION 'society_app has privileged role attributes; an authorized database administrator must correct them before grants are applied';
  END IF;
END $$;

BEGIN;
GRANT CONNECT ON DATABASE neondb TO society_app;
GRANT USAGE ON SCHEMA public TO society_app;
-- Read/insert/update everywhere; no TRUNCATE, no schema changes.
GRANT SELECT, INSERT, UPDATE ON ALL TABLES IN SCHEMA public TO society_app;
-- History tables are append-only for the app.
REVOKE UPDATE ON audit_logs, ledger_entries FROM society_app;
-- The only table the app deletes from: a phone's push token on logout / when expired.
GRANT DELETE ON user_devices TO society_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO society_app;
COMMIT;

\unset QUIET
SELECT rolname, rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolcanlogin
FROM pg_roles WHERE rolname = 'society_app';

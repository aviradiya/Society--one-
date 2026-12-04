-- Society One: least-privilege login for the running API.
-- society_app must not bypass RLS, inherit elevated memberships, or own application tables.
-- Safe to re-run; refuses to continue if existing ownership/memberships need admin cleanup.
-- Expects psql variable :app_password (never echoed).
\set ON_ERROR_STOP on
\set QUIET on

SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') AS role_exists \gset
\if :role_exists
  SELECT format('ALTER ROLE society_app LOGIN PASSWORD %L NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION NOINHERIT CONNECTION LIMIT 50', :'app_password') \gexec
\else
  SELECT format('CREATE ROLE society_app LOGIN PASSWORD %L NOSUPERUSER NOBYPASSRLS NOCREATEDB NOCREATEROLE NOREPLICATION NOINHERIT CONNECTION LIMIT 50', :'app_password') \gexec
\endif

DO $$
DECLARE app_role_oid oid;
BEGIN
  SELECT oid INTO app_role_oid FROM pg_roles WHERE rolname = 'society_app';
  IF EXISTS (
    SELECT 1 FROM pg_roles
    WHERE oid = app_role_oid
      AND (rolsuper OR rolbypassrls OR rolcreatedb OR rolcreaterole OR rolreplication OR rolinherit)
  ) THEN
    RAISE EXCEPTION 'society_app has privileged role attributes; an authorized database administrator must correct them before grants are applied';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_auth_members WHERE member = app_role_oid) THEN
    RAISE EXCEPTION 'society_app is a member of another role; an authorized database administrator must revoke memberships before grants are applied';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class WHERE relowner = app_role_oid AND relkind IN ('r','p','v','m','S','f')) THEN
    RAISE EXCEPTION 'society_app owns database objects; transfer ownership to an administrator before grants are applied';
  END IF;
END $$;

BEGIN;
GRANT CONNECT ON DATABASE neondb TO society_app;
GRANT USAGE ON SCHEMA public TO society_app;
-- Global reference data is read-only. Do not grant broad access to every public table:
-- companies, plans and subscriptions are not part of the runtime API's data path.
GRANT SELECT ON societies, roles TO society_app;

-- Global identity rows are required by Firebase onboarding and membership lookup.
-- Keep writes limited to the user directory; do not grant writes to other global tables.
GRANT SELECT, INSERT, UPDATE ON users TO society_app;

-- Tenant-owned operational data. Every table below is protected by forced RLS
-- in migrations 002 and/or 005. Explicit list prevents future tables receiving
-- privileges automatically.
GRANT SELECT, INSERT, UPDATE ON
  blocks, units, memberships, charge_heads, invoices, invoice_items, payments,
  ledger_entries, expenses, visitors, visitor_passes, complaints, complaint_comments,
  notices, polls, poll_votes, file_metadata, audit_logs, society_invitations
TO society_app;

-- History tables are append-only for the app.
REVOKE UPDATE ON audit_logs, ledger_entries FROM society_app;

-- Device tokens are global to a Firebase user; app code filters every operation by UID.
GRANT SELECT, INSERT, UPDATE, DELETE ON user_devices TO society_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO society_app;
COMMIT;

\unset QUIET
SELECT rolname, rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolreplication, rolinherit, rolcanlogin
FROM pg_roles WHERE rolname = 'society_app';

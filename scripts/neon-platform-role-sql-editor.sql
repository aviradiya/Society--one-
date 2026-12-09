-- DigiNest platform database role setup for the Neon SQL Editor.
-- Run on a dedicated Neon STAGING branch only, database neondb, connected as neondb_owner.
-- Never run this setup against production. Validate the role and API behavior in staging first.
-- This creates a passwordless LOGIN role with NO BYPASSRLS and no elevated role membership.
-- After this script succeeds, set/reset the role password in Neon Console > Roles.
-- Never put the generated password or connection string in GitHub or chat.

BEGIN;

DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'diginest_platform_app') THEN
    RAISE EXCEPTION 'diginest_platform_app already exists. Stop and inspect it; do not rerun this setup.';
  END IF;
END
$$;

CREATE ROLE diginest_platform_app
  LOGIN
  NOINHERIT
  NOBYPASSRLS
  NOSUPERUSER
  NOCREATEDB
  NOCREATEROLE
  NOREPLICATION
  CONNECTION LIMIT 3;

GRANT CONNECT ON DATABASE neondb TO diginest_platform_app;
GRANT USAGE ON SCHEMA public TO diginest_platform_app;
REVOKE CREATE ON SCHEMA public FROM diginest_platform_app;

GRANT SELECT ON TABLE platform_admins TO diginest_platform_app;
GRANT SELECT ON TABLE companies, societies TO diginest_platform_app;

GRANT INSERT (name, slug, status)
  ON TABLE companies TO diginest_platform_app;

GRANT INSERT (company_id, name, slug, address, city, state, status, is_demo)
  ON TABLE societies TO diginest_platform_app;

GRANT UPDATE (name, address, city, state, status, is_demo)
  ON TABLE societies TO diginest_platform_app;

COMMIT;

SELECT
  rolname,
  rolcanlogin,
  rolsuper,
  rolbypassrls,
  rolcreatedb,
  rolcreaterole,
  rolinherit
FROM pg_roles
WHERE rolname = 'diginest_platform_app';

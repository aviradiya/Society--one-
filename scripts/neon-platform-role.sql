-- Run with psql as a Neon role administrator AFTER 011_platform_admins.sql.
-- Creates a separate least-privilege login for Firebase-guarded platform endpoints.
-- companies, societies, and platform_admins are global platform tables; tenant tables
-- retain FORCE RLS. This role does not need BYPASSRLS.
-- Use a fresh role; if it already exists, stop and inspect it.
\set ON_ERROR_STOP on
SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'diginest_platform_app') AS role_exists \gset
\if :role_exists
  \echo 'diginest_platform_app already exists. Inspect its memberships and grants before continuing.'
  \quit
\endif

CREATE ROLE diginest_platform_app LOGIN NOBYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION CONNECTION LIMIT 3;
\password diginest_platform_app

BEGIN;
GRANT CONNECT ON DATABASE neondb TO diginest_platform_app;
GRANT USAGE ON SCHEMA public TO diginest_platform_app;
REVOKE CREATE ON SCHEMA public FROM diginest_platform_app;
GRANT SELECT ON TABLE platform_admins TO diginest_platform_app;
GRANT SELECT ON TABLE companies, societies TO diginest_platform_app;
GRANT INSERT (name, slug, status) ON TABLE companies TO diginest_platform_app;
GRANT INSERT (company_id, name, slug, address, city, state, status, is_demo) ON TABLE societies TO diginest_platform_app;
GRANT UPDATE (name, address, city, state, status, is_demo) ON TABLE societies TO diginest_platform_app;
COMMIT;

SELECT rolname, rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolcanlogin
FROM pg_roles WHERE rolname = 'diginest_platform_app';

-- Run with psql as a Neon role administrator AFTER 011_platform_admins.sql.
-- Creates a separate login for Firebase-guarded platform endpoints.
-- BYPASSRLS is required only for the three explicitly granted platform tables.
-- Use a fresh role; if it already exists, stop and inspect it.
\set ON_ERROR_STOP on
SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'diginest_platform_app') AS role_exists \gset
\if :role_exists
  \echo 'diginest_platform_app already exists. Inspect its memberships and grants before continuing.'
  \quit
\endif

CREATE ROLE diginest_platform_app LOGIN BYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION CONNECTION LIMIT 3;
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

-- Run with psql as a Neon role administrator AFTER 011_platform_admins.sql.
-- Creates a separate, narrowly granted login for Firebase-guarded platform endpoints.
-- BYPASSRLS is required only because the deployed companies/societies tables have FORCE RLS
-- without platform policies. This role receives NO privileges on tenant business tables.
\set ON_ERROR_STOP on
\prompt -s platform_password 'Password for diginest_platform_app: '

SELECT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'diginest_platform_app') AS role_exists \gset
\if :role_exists
  SELECT format(
    'ALTER ROLE diginest_platform_app LOGIN PASSWORD %L BYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT CONNECTION LIMIT 3',
    :'platform_password'
  ) \gexec
\else
  SELECT format(
    'CREATE ROLE diginest_platform_app LOGIN PASSWORD %L BYPASSRLS NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT NOREPLICATION CONNECTION LIMIT 3',
    :'platform_password'
  ) \gexec
\endif

BEGIN;
GRANT CONNECT ON DATABASE neondb TO diginest_platform_app;
GRANT USAGE ON SCHEMA public TO diginest_platform_app;
GRANT SELECT ON TABLE platform_admins TO diginest_platform_app;
GRANT SELECT, INSERT, UPDATE ON TABLE companies, societies TO diginest_platform_app;
COMMIT;

SELECT rolname, rolsuper, rolbypassrls, rolcreaterole, rolcreatedb, rolcanlogin
FROM pg_roles WHERE rolname = 'diginest_platform_app';

\unset platform_password

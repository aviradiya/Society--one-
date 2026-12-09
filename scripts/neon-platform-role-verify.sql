-- Read-only verification. Connect to Neon staging as diginest_platform_app.
-- This script does not create, update, or delete database objects or rows.
\set ON_ERROR_STOP on

DO $$
DECLARE
  role_row record;
BEGIN
  SELECT rolcanlogin, rolsuper, rolbypassrls, rolcreatedb, rolcreaterole, rolinherit
    INTO role_row
  FROM pg_roles
  WHERE rolname = current_user;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Current database role is missing from pg_roles';
  END IF;
  IF NOT role_row.rolcanlogin OR role_row.rolsuper OR NOT role_row.rolbypassrls
     OR role_row.rolcreatedb OR role_row.rolcreaterole OR role_row.rolinherit THEN
    RAISE EXCEPTION 'Platform role attributes do not match the least-privilege profile';
  END IF;

  IF EXISTS (SELECT 1 FROM pg_auth_members WHERE member = (SELECT oid FROM pg_roles WHERE rolname = current_user)) THEN
    RAISE EXCEPTION 'Platform role has role memberships; expected none';
  END IF;

  IF NOT has_table_privilege(current_user, 'public.platform_admins', 'SELECT')
     OR NOT has_table_privilege(current_user, 'public.companies', 'SELECT')
     OR NOT has_table_privilege(current_user, 'public.societies', 'SELECT') THEN
    RAISE EXCEPTION 'Required platform SELECT grants are missing';
  END IF;

  IF NOT has_column_privilege(current_user, 'public.companies', 'name', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.companies', 'slug', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.companies', 'status', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.societies', 'company_id', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.societies', 'name', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.societies', 'slug', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.societies', 'status', 'INSERT')
     OR NOT has_column_privilege(current_user, 'public.societies', 'is_demo', 'INSERT') THEN
    RAISE EXCEPTION 'Required column-level INSERT grants are missing';
  END IF;

  IF NOT has_column_privilege(current_user, 'public.societies', 'name', 'UPDATE')
     OR NOT has_column_privilege(current_user, 'public.societies', 'status', 'UPDATE')
     OR has_column_privilege(current_user, 'public.companies', 'name', 'UPDATE')
     OR has_column_privilege(current_user, 'public.companies', 'status', 'UPDATE')
     OR has_column_privilege(current_user, 'public.societies', 'company_id', 'UPDATE')
     OR has_column_privilege(current_user, 'public.societies', 'slug', 'UPDATE')
     OR has_column_privilege(current_user, 'public.societies', 'created_at', 'UPDATE') THEN
    RAISE EXCEPTION 'Column-level UPDATE grants are missing or too broad';
  END IF;

  IF has_table_privilege(current_user, 'public.users', 'SELECT')
     OR has_table_privilege(current_user, 'public.memberships', 'SELECT')
     OR has_table_privilege(current_user, 'public.units', 'SELECT')
     OR has_table_privilege(current_user, 'public.invoices', 'SELECT')
     OR has_table_privilege(current_user, 'public.visitors', 'SELECT') THEN
    RAISE EXCEPTION 'Platform role can read tenant data tables';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'companies'
      AND c.relrowsecurity AND c.relforcerowsecurity
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'public' AND c.relname = 'societies'
      AND c.relrowsecurity AND c.relforcerowsecurity
  ) THEN
    RAISE EXCEPTION 'Expected forced RLS is not enabled on companies and societies';
  END IF;
END $$;

SELECT current_database() AS database_name, current_user AS verified_role,
       'PASS: isolated platform role attributes and grants' AS result;

-- Society One: READ-ONLY database inventory.
-- Reads only catalog metadata and row-count estimates. It never reads table contents
-- (no names, phone numbers or money), and the whole session is forced read-only.
\set ON_ERROR_STOP on
SET default_transaction_read_only = on;
BEGIN READ ONLY;

\echo '## Connection'
SELECT current_database() AS database, current_user AS role, version() AS server;

\echo '## Runtime role attributes (must NOT be superuser or bypass RLS for the API)'
SELECT rolname, rolsuper, rolbypassrls, rolcreaterole, rolcreatedb
FROM pg_roles WHERE rolname = current_user;

\echo '## Schemas'
SELECT nspname AS schema FROM pg_namespace
WHERE nspname NOT IN ('pg_catalog','information_schema') AND nspname NOT LIKE 'pg_toast%' AND nspname NOT LIKE 'pg_temp%'
ORDER BY 1;

\echo '## Tables, approximate rows (estimate from statistics, contents not read), RLS status'
SELECT n.nspname AS schema, c.relname AS table_name,
       CASE c.reltuples WHEN -1 THEN 'never analysed' ELSE c.reltuples::bigint::text END AS approx_rows,
       c.relrowsecurity AS rls_enabled, c.relforcerowsecurity AS rls_forced
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('r','p') AND n.nspname NOT IN ('pg_catalog','information_schema') AND n.nspname NOT LIKE 'pg_toast%'
ORDER BY 1, 2;

\echo '## Views, sequences and other objects'
SELECT n.nspname AS schema, c.relname AS name,
       CASE c.relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized view' WHEN 'S' THEN 'sequence' WHEN 'f' THEN 'foreign table' END AS kind
FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE c.relkind IN ('v','m','S','f') AND n.nspname NOT IN ('pg_catalog','information_schema')
ORDER BY 1, 3, 2;

\echo '## Row-level security policies'
SELECT schemaname, tablename, policyname FROM pg_policies ORDER BY 1, 2, 3;

\echo '## Extensions'
SELECT extname, extversion FROM pg_extension ORDER BY 1;

\echo '## Does this look like the Society One schema?'
SELECT expected AS table_name, to_regclass('public.' || expected) IS NOT NULL AS present
FROM unnest(ARRAY['companies','plans','societies','subscriptions','blocks','units','users','roles','memberships',
  'charge_heads','invoices','invoice_items','payments','ledger_entries','expenses','visitors','visitor_passes',
  'complaints','complaint_comments','notices','polls','poll_votes','user_devices','file_metadata','audit_logs',
  'society_invitations']) AS expected
ORDER BY 1;

\echo '## Visitor gate / guest pass columns (migrations 019 and 020)'
SELECT t.table_name, t.column_name,
       EXISTS (SELECT 1 FROM information_schema.columns c
               WHERE c.table_schema = 'public' AND c.table_name = t.table_name AND c.column_name = t.column_name) AS present
FROM (VALUES ('visitors','vehicle_number'), ('society_invitations','display_name'),
             ('visitor_passes','visitor_name'), ('visitor_passes','purpose'),
             ('visitor_passes','valid_date'), ('visitor_passes','is_pre_approved'),
             ('visitor_entries','id')) AS t(table_name, column_name)
ORDER BY 1, 2;

\echo '## API role (society_app) privileges on visitor tables'
SELECT table_name, string_agg(privilege_type, ', ' ORDER BY privilege_type) AS privileges
FROM information_schema.role_table_grants
WHERE grantee = 'society_app' AND table_name IN ('visitors','visitor_passes','visitor_entries')
GROUP BY 1 ORDER BY 1;

ROLLBACK;

-- Society One tenant isolation policies
-- Apply only after 001_initial_schema.sql on a fresh development database.
-- API transactions MUST set app.current_society_id with SET LOCAL before queries.
-- The application DB role must not be SUPERUSER or BYPASSRLS.
BEGIN;

DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY[
    'subscriptions','blocks','units','memberships','charge_heads','invoices',
    'invoice_items','payments','ledger_entries','expenses','visitors','visitor_passes',
    'complaints','complaint_comments','notices','polls','poll_votes','file_metadata','audit_logs'
  ]
  LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    EXECUTE format(
      'CREATE POLICY tenant_isolation ON %I USING (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid) WITH CHECK (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid)',
      t
    );
  END LOOP;
END $$;

COMMIT;

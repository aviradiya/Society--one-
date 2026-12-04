-- Read-only verification for the fresh Neon setup.
\set ON_ERROR_STOP on

DO $$
DECLARE
  missing_count integer;
  demo_count integer;
  wing_count integer;
  rls_count integer;
BEGIN
  SELECT count(*) INTO missing_count
  FROM (VALUES
    ('companies'),('plans'),('societies'),('subscriptions'),('blocks'),('units'),
    ('users'),('roles'),('memberships'),('charge_heads'),('invoices'),
    ('invoice_items'),('payments'),('ledger_entries'),('expenses'),('visitors'),
    ('visitor_passes'),('complaints'),('complaint_comments'),('notices'),('polls'),
    ('poll_votes'),('user_devices'),('file_metadata'),('audit_logs'),('society_invitations')
  ) AS expected(table_name)
  WHERE to_regclass('public.' || expected.table_name) IS NULL;

  IF missing_count <> 0 THEN
    RAISE EXCEPTION 'Verification failed: % expected tables are missing', missing_count;
  END IF;

  SELECT count(*) INTO demo_count FROM societies
  WHERE slug='demo-society' AND is_demo=true AND city='Surat' AND state='Gujarat';
  IF demo_count <> 1 THEN
    RAISE EXCEPTION 'Expected exactly one synthetic Demo Society in Surat; found %', demo_count;
  END IF;

  PERFORM set_config('app.current_society_id', (SELECT id::text FROM societies WHERE slug='demo-society'), true);

  SELECT count(*) INTO wing_count FROM blocks b
  JOIN societies s ON s.id=b.society_id
  WHERE s.slug='demo-society' AND b.name IN ('A Wing','B Wing');
  IF wing_count <> 2 THEN
    RAISE EXCEPTION 'Expected A Wing and B Wing in Demo Society; found %', wing_count;
  END IF;

  SELECT count(*) INTO rls_count
  FROM pg_class c
  JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public'
    AND c.relname IN (
      'subscriptions','blocks','units','memberships','charge_heads','invoices',
      'invoice_items','payments','ledger_entries','expenses','visitors','visitor_passes',
      'complaints','complaint_comments','notices','polls','poll_votes','file_metadata','audit_logs','society_invitations'
    )
    AND c.relrowsecurity=true AND c.relforcerowsecurity=true;
  IF rls_count <> 20 THEN
    RAISE EXCEPTION 'Expected RLS and FORCE RLS on 20 tenant tables including invitations; found %', rls_count;
  END IF;
END $$;

SELECT 'PASS: core tables, Demo Society seed, A Wing/B Wing, and tenant RLS verified.' AS verification_result;

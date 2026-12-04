-- Run AS society_app. Fails unless tenant RLS hides rows outside the selected society.
\set ON_ERROR_STOP on
SELECT current_user AS connected_as;

DO $$
DECLARE
  demo_id uuid;
  no_context_count bigint;
  no_context_invitation_count bigint;
  demo_count bigint;
  other_count bigint;
BEGIN
  IF current_user <> 'society_app' THEN
    RAISE EXCEPTION 'Run this verification as society_app, not %', current_user;
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = current_user AND (rolsuper OR rolbypassrls)) THEN
    RAISE EXCEPTION 'FAIL: % can bypass RLS', current_user;
  END IF;

  PERFORM set_config('app.current_society_id', '', true);
  SELECT count(*) INTO no_context_count FROM units;
  IF no_context_count <> 0 THEN
    RAISE EXCEPTION 'RLS FAIL: expected 0 units without tenant context, found %', no_context_count;
  END IF;
  SELECT count(*) INTO no_context_invitation_count FROM society_invitations;
  IF no_context_invitation_count <> 0 THEN
    RAISE EXCEPTION 'RLS FAIL: expected 0 invitations without tenant context or token hash, found %', no_context_invitation_count;
  END IF;

  SELECT id INTO demo_id FROM societies
  WHERE is_demo = true
  ORDER BY created_at
  LIMIT 1;
  IF demo_id IS NULL THEN
    RAISE EXCEPTION 'No Demo Society found for RLS verification';
  END IF;

  PERFORM set_config('app.current_society_id', demo_id::text, true);
  SELECT count(*) INTO demo_count FROM units;
  IF demo_count = 0 THEN
    RAISE EXCEPTION 'RLS verification inconclusive: Demo Society has no visible units';
  END IF;

  PERFORM set_config('app.current_society_id', '00000000-0000-4000-8000-000000000000', true);
  SELECT count(*) INTO other_count FROM units;
  IF other_count <> 0 THEN
    RAISE EXCEPTION 'RLS FAIL: expected 0 units for unrelated tenant context, found %', other_count;
  END IF;

  RAISE NOTICE 'PASS: no-context units=0, no-context invitations=0, demo-visible units=%, unrelated-tenant units=0', demo_count;
END $$;

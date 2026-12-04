-- Executed as society_app against a disposable PostgreSQL instance.
\set ON_ERROR_STOP on
DO $$
DECLARE
  demo_id uuid;
  second_id uuid;
  demo_units bigint;
  second_units bigint;
  invitation_count bigint;
BEGIN
  IF current_user <> 'society_app' THEN
    RAISE EXCEPTION 'Must run as society_app';
  END IF;

  SELECT id INTO demo_id FROM societies WHERE slug='demo-society';
  SELECT id INTO second_id FROM societies WHERE slug='second-test-society';
  IF demo_id IS NULL OR second_id IS NULL THEN
    RAISE EXCEPTION 'Both CI societies must exist';
  END IF;

  PERFORM set_config('app.current_society_id', demo_id::text, true);
  SELECT count(*) INTO demo_units FROM units;
  IF demo_units <> 5 THEN
    RAISE EXCEPTION 'Demo tenant expected 5 units, found %', demo_units;
  END IF;
  SELECT count(*) INTO invitation_count FROM society_invitations;
  IF invitation_count <> 1 THEN
    RAISE EXCEPTION 'Demo tenant expected 1 invitation, found %', invitation_count;
  END IF;

  PERFORM set_config('app.current_society_id', second_id::text, true);
  SELECT count(*) INTO second_units FROM units;
  IF second_units <> 1 THEN
    RAISE EXCEPTION 'Second tenant expected 1 unit, found %', second_units;
  END IF;
  SELECT count(*) INTO invitation_count FROM society_invitations;
  IF invitation_count <> 1 THEN
    RAISE EXCEPTION 'Second tenant expected 1 invitation, found %', invitation_count;
  END IF;

  PERFORM set_config('app.current_society_id', '', true);
  SELECT count(*) INTO demo_units FROM units;
  IF demo_units <> 0 THEN
    RAISE EXCEPTION 'No tenant context exposed % units', demo_units;
  END IF;
  SELECT count(*) INTO invitation_count FROM society_invitations;
  IF invitation_count <> 0 THEN
    RAISE EXCEPTION 'No tenant context exposed % invitations', invitation_count;
  END IF;

  PERFORM set_config('app.invitation_token_hash', repeat('a',64), true);
  SELECT count(*) INTO invitation_count FROM society_invitations;
  IF invitation_count <> 1 THEN
    RAISE EXCEPTION 'Exact token bootstrap should expose exactly one invitation, found %', invitation_count;
  END IF;

  PERFORM set_config('app.invitation_token_hash', repeat('c',64), true);
  SELECT count(*) INTO invitation_count FROM society_invitations;
  IF invitation_count <> 0 THEN
    RAISE EXCEPTION 'Unknown token exposed % invitations', invitation_count;
  END IF;

  RAISE NOTICE 'PASS: two-tenant unit and invitation isolation; empty context denies rows; exact invitation token reveals only one row';
END $$;

-- Run AS society_app. Proves RLS hides other societies' rows from the API login.
\set ON_ERROR_STOP on
SELECT current_user AS connected_as;
BEGIN READ ONLY;
SELECT count(*) AS units_visible_without_society FROM units;
SELECT set_config('app.current_society_id', (SELECT id::text FROM societies WHERE is_demo ORDER BY created_at LIMIT 1), true) IS NOT NULL AS demo_society_selected;
SELECT count(*) AS units_visible_in_demo_society FROM units;
SELECT set_config('app.current_society_id', '00000000-0000-4000-8000-000000000000', true) IS NOT NULL AS other_society_selected;
SELECT count(*) AS units_visible_in_other_society FROM units;
ROLLBACK;
DO $$
BEGIN
  IF (SELECT rolbypassrls OR rolsuper FROM pg_roles WHERE rolname = current_user) THEN
    RAISE EXCEPTION 'FAIL: % can bypass RLS', current_user;
  END IF;
  RAISE NOTICE 'PASS: % is subject to tenant row-level security', current_user;
END $$;

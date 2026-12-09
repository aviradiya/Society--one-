-- Run with psql as the database owner AFTER database/migrations/011_platform_admins.sql.
-- Prompts for the first platform administrator Firebase UID without storing it in source control.
\set ON_ERROR_STOP on
\prompt platform_admin_uid 'First platform administrator Firebase UID: '
INSERT INTO platform_admins (firebase_uid, status)
VALUES (:'platform_admin_uid', 'active')
ON CONFLICT (firebase_uid) DO NOTHING;
\unset platform_admin_uid

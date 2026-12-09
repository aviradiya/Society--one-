-- Platform-level administrators are separate from society-scoped memberships.
-- Numbered after the existing 001-010 migrations to avoid the historical 003 filename collision.
-- Apply as the database owner. Bootstrap the first admin separately with
-- scripts/bootstrap-platform-admin.sql; never commit a Firebase UID into migrations.
BEGIN;
CREATE TABLE IF NOT EXISTS platform_admins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  firebase_uid varchar(128) NOT NULL UNIQUE,
  status varchar(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active','disabled')),
  created_at timestamptz NOT NULL DEFAULT now()
);
COMMIT;

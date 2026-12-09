-- Platform-level administrators are separate from society-scoped memberships.
-- Numbered after the existing 001-010 migrations to avoid the historical 003 filename collision.
-- Apply as the database owner before configuring PLATFORM_DATABASE_URL.
BEGIN;
CREATE TABLE IF NOT EXISTS platform_admins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  firebase_uid varchar(128) NOT NULL UNIQUE,
  status varchar(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active','disabled')),
  created_at timestamptz NOT NULL DEFAULT now()
);
-- Keep a disabled admin disabled if this migration is safely re-run.
INSERT INTO platform_admins (firebase_uid, status)
VALUES ('YXbgxquZ5FbGRB5AZfMfLeuJQsE3', 'active')
ON CONFLICT (firebase_uid) DO NOTHING;
COMMIT;

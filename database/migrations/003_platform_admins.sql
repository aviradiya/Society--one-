-- Platform-level administrators are separate from society-scoped memberships.
-- This bootstrap UID is the owner identity supplied for DigiNest platform administration.
BEGIN;
CREATE TABLE IF NOT EXISTS platform_admins (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  firebase_uid varchar(128) NOT NULL UNIQUE,
  status varchar(20) NOT NULL DEFAULT 'active' CHECK (status IN ('active','disabled')),
  created_at timestamptz NOT NULL DEFAULT now()
);
INSERT INTO platform_admins (firebase_uid, status)
VALUES ('YXbgxquZ5FbGRB5AZfMfLeuJQsE3', 'active')
ON CONFLICT (firebase_uid) DO UPDATE SET status = 'active';
COMMIT;

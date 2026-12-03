-- Invitation tokens are looked up by hash before tenant context is known.
-- Keep this table out of tenant RLS intentionally; the API must expose no list/read
-- endpoint and must query by token_hash only, then set tenant context and lock row.
BEGIN;

CREATE TABLE society_invitations (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
  unit_id uuid,
  phone_e164 varchar(20) NOT NULL,
  role_id uuid NOT NULL REFERENCES roles(id),
  token_hash char(64) NOT NULL UNIQUE,
  expires_at timestamptz NOT NULL,
  redeemed_at timestamptz,
  revoked_at timestamptz,
  invited_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  CHECK (left(phone_e164, 1) = '+' AND substring(phone_e164 from 2) ~ '^[1-9][0-9]{7,14}$'),
  CHECK (expires_at > created_at),
  CHECK (NOT (redeemed_at IS NOT NULL AND revoked_at IS NOT NULL)),
  FOREIGN KEY (society_id, unit_id) REFERENCES units(society_id, id)
);

CREATE INDEX idx_society_invitations_society_created
  ON society_invitations(society_id, created_at DESC);
CREATE INDEX idx_society_invitations_pending_expiry
  ON society_invitations(expires_at)
  WHERE redeemed_at IS NULL AND revoked_at IS NULL;
CREATE UNIQUE INDEX uq_society_invitation_active_phone_role
  ON society_invitations(society_id, phone_e164, role_id)
  WHERE redeemed_at IS NULL AND revoked_at IS NULL;

COMMIT;

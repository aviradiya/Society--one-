-- Scope invitation bootstrap lookup to a single high-entropy token hash.
-- Admin listing/creation/revocation remains scoped by app.current_society_id.
-- Redemption sets app.invitation_token_hash before the initial tenant lookup.
BEGIN;
ALTER TABLE society_invitations ENABLE ROW LEVEL SECURITY;
ALTER TABLE society_invitations FORCE ROW LEVEL SECURITY;
CREATE POLICY invitation_access ON society_invitations
  USING (
    society_id = nullif(current_setting('app.current_society_id', true), '')::uuid
    OR token_hash = nullif(current_setting('app.invitation_token_hash', true), '')
  )
  WITH CHECK (
    society_id = nullif(current_setting('app.current_society_id', true), '')::uuid
  );
COMMIT;

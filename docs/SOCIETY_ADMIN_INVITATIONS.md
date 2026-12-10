# Society One — Society Admin invitations

The API now provides these invitation endpoints:

- `POST /society/invitations` — Firebase bearer token + `X-Society-Id`; active Society Admin membership required. Body: `phoneE164`, `roleCode` (`resident`, `committee_member`, or `guard`), optional `unitId`, optional `expiresInDays` (1–30, default 7). Returns the raw random invitation secret once.
- `DELETE /society/invitations/:invitationId` — same authorization; revokes a pending invitation.
- `POST /society/invitations/redeem` — Firebase bearer token required; body contains only `secret`. The phone number, society, role and unit are taken from verified token/invitation data, never from the request body.

## Security behavior

- Society Admin role is required for issue/revoke. Company Admin and society admins cannot use this endpoint to invite privileged admin roles.
- The invitee must sign in with Firebase Phone Authentication and the verified E.164 phone must exactly match the invitation.
- Secret has 256 bits of cryptographic entropy; only its SHA-256 hash is stored.
- Redemption is a single transaction with row locking and a single-use marker.
- The raw secret is returned only on creation; no invitation listing endpoint exposes it.

## Remaining before production

- Add distributed rate limiting for create/redeem and abuse monitoring.
- Add paginated invitation/member listing and admin UI.
- Add SMS/WhatsApp delivery after the delivery provider and cost are approved.
- Add PostgreSQL integration tests for RLS, creation, revocation, expiry, phone mismatch, and simultaneous redemption.
- Run migrations 001–003 and demo seed against a disposable PostgreSQL instance; no production database has been changed.
- Verify all role and unit constraints against the final database schema.

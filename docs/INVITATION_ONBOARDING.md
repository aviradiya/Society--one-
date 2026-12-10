# Society One — Invitation onboarding

## Current backend foundation

- A society admin will issue an invitation for an exact E.164 phone number, role, and optional unit.
- Invitation secrets must be generated with `InvitationOnboardingService.createSecret()`; store only `hashSecret(secret)` in PostgreSQL and deliver the raw secret once through an approved channel.
- Secrets have 256 bits of entropy, are single-use, and are checked for expiry, revocation, and exact phone match.
- The redeeming user must first authenticate with Firebase Phone Authentication. The API trusts only the verified `phone_number` claim in the Firebase ID token; the client cannot submit a different phone, role, unit, or society.
- Redemption locks the invitation row, creates/links the user, activates the invited membership, and marks the invitation redeemed in one database transaction.
- Unknown Firebase users cannot self-enrol. No public auto-join route exists.

## Tenant isolation detail

The invitation table is intentionally not covered by the generic tenant RLS migration because redemption must locate the tenant from a token hash before it can set tenant context. The only unscoped lookup in the API database helper selects `society_id` by the unguessable token hash. It returns no invitation details. The same transaction then sets `app.current_society_id`, locks and re-reads the invitation, and performs all tenant-owned writes under RLS.

Do not add invitation list/read endpoints without explicit tenant authorization. Admin invitation creation and revocation endpoints must use Firebase authentication plus an active Society Admin membership guard, validate that the selected unit belongs to the same society, and rate-limit issuance and redemption.

## Not production-ready yet

This commit adds the schema and redemption service foundation only. It does not add an HTTP endpoint, invitation delivery (SMS/WhatsApp/email), admin UI, rate limiter, or PostgreSQL integration tests. Migrations and seed have not yet been executed against a real PostgreSQL database.

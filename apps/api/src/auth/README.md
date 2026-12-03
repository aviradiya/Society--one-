# Authentication module plan

1. Flutter obtains a Firebase Phone Auth ID token after OTP verification.
2. Client sends the ID token as `Authorization: Bearer <token>`.
3. NestJS Firebase Admin verifies signature, issuer, audience, expiry and revocation.
4. Backend resolves the internal user and active society memberships from PostgreSQL.
5. Every protected request authorizes the requested society against the authenticated membership.

Never accept a client-provided `society_id` as proof of access. Do not store passwords or OTP codes in PostgreSQL. Do not store society business records in Firestore. Keep service account credentials outside Git and deployment logs.

This is a design note; the Firebase token guard and membership authorization are not implemented yet.

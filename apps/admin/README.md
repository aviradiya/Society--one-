# Society One Admin Panel

Next.js admin web interface for the Society One pilot.

## Features in this delivery

- Firebase Phone Authentication with OTP and invisible reCAPTCHA.
- Firebase ID token sent to the NestJS API as a Bearer token.
- Society-scoped member directory with search and pagination.
- Create member invitations for Resident, Committee Member, and Guard.
- Displays the one-time invitation secret with a copy action.

## Local setup

1. Install Node.js 20 or newer.
2. Copy `.env.example` to `.env.local`.
3. Fill in Firebase Web App config and the API base URL.
4. Run `npm install`, then `npm run dev`.
5. Open `http://localhost:3000`.

The Firebase project must have Phone sign-in enabled and the local/production web origins authorized. The API must allow the admin panel origin in `CORS_ORIGINS`.

## Important

- Only active Society Admin memberships can load the directory or create invitations; the API enforces this independently of the UI.
- Society ID and optional Flat ID are UUIDs created in the backend database.
- The invitation secret is displayed once. Share it securely with the invited person.
- This is an initial admin interface, not a public production launch. It does not yet provide society selection discovery, member status changes, invitation delivery, or a deployment environment.

# Tenant-scoped database access

- Configure `DATABASE_URL` for a PostgreSQL role that is not a superuser and does not have BYPASSRLS.
- `TenantDatabaseService.withSociety()` opens a transaction and sets `app.current_society_id` using transaction-local `set_config(..., true)`; this prevents tenant context leaking through pooled connections.
- The membership guard treats `X-Society-Id` only as a requested tenant, then verifies active membership inside that tenant's RLS-scoped transaction using the Firebase UID already verified by `FirebaseAuthGuard`.
- Apply guards in this order on protected controllers: `@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)`.
- The database schema currently has no Firebase user provisioning/onboarding endpoint. A user must already exist in `users` and have an active `memberships` row before this guard grants access.
- Do not use the postgres superuser for API runtime. RLS policies are not a substitute for role authorization or input validation.
- These services are code foundations only; integration tests against a real PostgreSQL instance are still required.

# Tenant-scoped database access

- Configure `DATABASE_URL` for a PostgreSQL role that is not a superuser and does not have BYPASSRLS.
- `TenantDatabaseService.withSociety()` opens a transaction and sets `app.current_society_id` using transaction-local `set_config(..., true)`; this prevents tenant context leaking through pooled connections.
- The membership guard treats `X-Society-Id` only as a requested tenant, then verifies active membership inside that tenant's RLS-scoped transaction using the Firebase UID already verified by `FirebaseAuthGuard`.
- Apply guards in this order on protected controllers: `@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)`.
- The database schema currently has no Firebase user provisioning/onboarding endpoint. A user must already exist in `users` and have an active `memberships` row before this guard grants access.
- Do not use the postgres superuser for API runtime. RLS policies are not a substitute for role authorization or input validation.
- These services are code foundations only; integration tests against a real PostgreSQL instance are still required.

## Platform administration database access

- Keep `DATABASE_URL` on the normal `society_app` role with `NOBYPASSRLS`; it remains the only connection used by society-scoped application services.
- Platform-admin endpoints use a separate `PLATFORM_DATABASE_URL` connection and `PlatformDatabaseService`. Configure it with the dedicated `diginest_platform_app` login created by `scripts/neon-platform-role.sql`.
- That dedicated login has `BYPASSRLS` only because the deployed `companies` and `societies` tables may have forced RLS without a platform policy. It receives `SELECT` on `companies` and `societies`, column-limited `INSERT` on the fields used to create them, column-limited `UPDATE` only on society name/address/city/state/status/demo flag, and `SELECT` on `platform_admins`. It cannot change company ownership, IDs, slugs, or creation timestamps, and must not receive access to tenant data tables.
- Only `FirebaseAuthGuard` + `PlatformAdminGuard`-protected controller paths may use this pool. Never inject `PlatformDatabaseService` into tenant-facing services.
- Apply `database/migrations/011_platform_admins.sql` as the database owner, run `scripts/bootstrap-platform-admin.sql` to enter the first Firebase UID interactively, then run `scripts/neon-platform-role.sql` as a role administrator, and configure `PLATFORM_DATABASE_URL` as a server-side secret. Do not paste connection strings or passwords into chat or source control.
- Verify the role grants and RLS behavior in staging before production deployment. Connect to the staging database as `diginest_platform_app` and run `scripts/neon-platform-role-verify.sql`; it is read-only and fails if the role attributes, grants, or tenant-table restrictions do not match expectations. Then run the API's platform controller integration tests against staging using a dedicated test platform-admin UID and disposable test company/society records. Clean up only those test records after confirming ownership and references. The separate role is a narrow operational exception, not a replacement for tenant RLS.

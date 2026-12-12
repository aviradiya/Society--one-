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
- Migrations 001 and 002 define `companies` and `societies` as global platform metadata tables; they are not among the society-owned tables protected by FORCE RLS. The Neon screenshot verification matched that schema. Therefore the dedicated platform login does **not** need `BYPASSRLS`: it is created with `NOBYPASSRLS`, no role memberships, and explicit grants only on `platform_admins`, `companies`, and `societies`. Tenant business tables remain inaccessible to it.
- It receives `SELECT` on the three platform tables, column-limited `INSERT` on the fields used to create companies/societies, and column-limited `UPDATE` only on society name/address/city/state/status/demo flag. It cannot change company ownership, IDs, slugs, or creation timestamps.
- Only `FirebaseAuthGuard` + `PlatformAdminGuard`-protected controller paths may use this pool. Never inject `PlatformDatabaseService` into tenant-facing services.
- Apply `database/migrations/011_platform_admins.sql` as the database owner and run `scripts/bootstrap-platform-admin.sql` to enter the first Firebase UID interactively. For the Neon SQL Editor, run `scripts/neon-platform-role-sql-editor.sql` as `neondb_owner` on the `production` branch and `neondb` database. This creates the dedicated login without a password and without `neon_superuser` membership; then set/reset its generated password in Neon Console → Roles. Do not paste connection strings or passwords into chat or source control. The older `scripts/neon-platform-role.sql` is for `psql` only.
- Verify the role grants in staging before production deployment. Connect to the staging database as `diginest_platform_app` and run `scripts/neon-platform-role-verify.sql`; it is read-only and checks the NOBYPASSRLS role profile, explicit platform grants, and tenant-table restrictions. Then run the API's platform controller integration tests against staging using a dedicated test platform-admin UID and disposable test company/society records. Clean up only those test records after confirming ownership and references. This separate login is a narrow access boundary, not a replacement for tenant RLS.

## Startup migration 022 — society unit labels

The API checks/applies `database/migrations/022_society_unit_label.sql` during NestJS startup through `PlatformDatabaseService`. Configure `MIGRATIONS_DATABASE_URL` on the Render API service with the Neon schema-owner connection (for example, the `neondb_owner` role). `MIGRATIONS_DB_PASSWORD` is optional when the password is already embedded in that URL.

Do not point this variable at the normal `society_app` login: that login intentionally has no DDL privileges. Keep `DATABASE_URL` on `society_app` for normal application traffic. If `MIGRATIONS_DATABASE_URL` is absent, the API logs a warning and does not attempt schema changes with the restricted app role.

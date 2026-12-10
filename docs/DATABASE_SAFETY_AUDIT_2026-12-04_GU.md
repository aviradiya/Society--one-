# Database Safety Audit — pre-deployment checklist

Date: 2026-12-04
Repository: `aviradiya/Society--one-`
Branch reviewed: `main`

## Scope and limits

This is a source-code review of the repository's current PostgreSQL migrations, seed, NestJS database access helpers, and Neon setup scripts. It is **not** a live inspection of the Neon project, production database, credentials, backup configuration, or deployed API. No database connection or migration was run as part of this review.

## Confirmed from repository source

1. The current repository has three migrations: `001_initial_schema.sql`, `002_tenant_rls.sql`, and `003_society_invitations.sql`. This is the current three-migration code line, not the separate 23-migration Phase 120 package.
2. Migration 001 is a fresh-schema migration and creates the base tables. It is not an upgrade migration.
3. Migration 002 enables and forces RLS on 19 society-scoped tables. Its policy uses transaction-local `app.current_society_id`.
4. Migration 003 deliberately leaves `society_invitations` outside tenant RLS so a high-entropy token hash can be looked up before tenant context is known. Its comments require token-hash-only lookup and no general list/read endpoint.
5. `TenantDatabaseService.withSociety()` opens a transaction and sets tenant context with transaction-local `set_config(..., true)`. `SocietyMembershipGuard` verifies active membership inside that scoped transaction before accepting the requested society.
6. Invitation redemption locks the invitation row and checks expiry, revocation, redemption state, and verified Firebase phone match.
7. The database README explicitly says the API database role must not be superuser or have `BYPASSRLS`, and that real-PostgreSQL integration tests are still required.
8. The demo seed contains synthetic data only, including Demo Society in Surat, A Wing, B Wing, five sample units, and ₹1,500 monthly maintenance.

## Risks and required checks before any live deployment

### A. Preserve the existing Neon database

- Do not run `setup-neon-demo-society.sh` against the existing `production / neondb` unless it is independently confirmed to be a new, empty database.
- The current preflight checks user tables, views, materialized views, sequences, and foreign tables. It does not prove that a database is the intended target, nor does it inspect every possible non-table object or prove that a backup is restorable.
- Do not use the fresh setup script as an upgrade path.
- If the existing database has any data or schema, first inventory it and design a separately reviewed migration plan. Do not reset or drop it to make this script pass.

### B. Database role and tenant isolation

Before connecting the API to any shared database, verify the exact runtime role:
- `rolsuper = false`
- `rolbypassrls = false`
- It is not the Neon owner/admin role used for migrations.
- It has only the minimum required privileges.
- Runtime connections use TLS.

Run an RLS integration test using the actual runtime role and two different society IDs. Confirm that reads and writes for tenant A cannot see or modify tenant B, including pooled-connection reuse and transaction rollback paths. The existing unit test only checks the unconfigured-database case; it is not a substitute for these tests.

### C. Backup and recovery

Before modifying any existing Neon database:
- Confirm the Neon project's available backup/PITR retention and restore capabilities in its current plan/settings.
- Create or verify a recoverable restore point/branch before changes.
- Document the restore procedure and perform a restore drill into a separate branch/database.
- Record who is authorized to approve production changes.

No backup status, retention setting, or successful restore was verifiable from repository files.

### D. Deployment workflow

The manual GitHub Actions workflow is gated by a boolean confirmation and a preflight check. The boolean is an operator confirmation, not proof of emptiness or proof that the secret points to the intended Neon database. Before running it, verify the GitHub Environment `neon-production`, its protection rules, and the `NEON_DATABASE_URL` target without exposing the secret.

### E. Application readiness

Before live use, complete:
- PostgreSQL integration tests with the restricted runtime role.
- Firebase identity and membership onboarding tests.
- API authorization tests for each role.
- Backup/restore drill.
- Production health check and read/write smoke test.
- Monitoring, alerting, and incident rollback plan.


## Additional source-review findings

### F. RLS coverage boundaries

The 19-table policy list is limited to tables with a direct `society_id`. Global tables such as `companies`, `plans`, `societies`, `users`, `roles`, and `user_devices` are not covered by that tenant policy. This may be intentional for shared identity/catalog data, but each API query and endpoint using those tables still needs explicit authorization and data-minimization review. Do not assume every table in the database is protected by tenant RLS.

The RLS policy reads `app.current_society_id` from a PostgreSQL session setting. This protects against accidentally unscoped queries when the application controls SQL execution, but it is not a boundary against arbitrary SQL execution under the runtime role: SQL injection or compromised application code able to issue SQL could set that custom setting. Parameterized queries, least privilege, safe query construction, and application security testing remain essential.

### G. Schema consistency checks

- `subscriptions` stores both `company_id` and `society_id`, but the initial schema does not declare a composite foreign key proving that the selected society belongs to that company. Add a reviewed constraint or enforce and test this invariant in application logic before subscription administration is enabled.
- The global `users` table has unique Firebase UID and phone number constraints. This means one phone number cannot be associated with multiple user rows; confirm that this matches the intended household/account model.
- `user_devices` is global by `user_id`, not society-scoped. Device registration and notification endpoints must authorize ownership of the Firebase user and must not accept another user's device token.

These are source-level observations, not evidence of live data corruption.

### H. CI status for this audit document

The GitHub Actions run associated with the audit-document commit completed successfully for **Society One API CI** (run ID `47269853956`). This validates the configured API CI workflow for that commit; it does not run a live Neon connection, verify RLS against PostgreSQL, or prove backup/restore readiness.

## Decision

**STOP — no live migration is approved by this audit.**

The next safe action is to inspect the existing Neon database non-destructively (schema inventory and role attributes), then confirm backup/restore capability. Only after those facts are known should an upgrade plan be drafted. The existing `production / neondb` database must remain untouched until then.

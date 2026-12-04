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

## Decision

**STOP — no live migration is approved by this audit.**

The next safe action is to inspect the existing Neon database non-destructively (schema inventory and role attributes), then confirm backup/restore capability. Only after those facts are known should an upgrade plan be drafted. The existing `production / neondb` database must remain untouched until then.

# Society One tenant isolation and demo data

## Tenant isolation (migration 002)
- Run migration 001 first, then migration 002, only on a fresh development database.
- The RLS policy filters every society-owned table using PostgreSQL session setting `app.current_society_id`.
- Each authenticated request must first verify Firebase identity, resolve an active membership from trusted server-side records, then start a database transaction and run `SET LOCAL app.current_society_id = '<verified-society-uuid>'` before any society-scoped query.
- Never set the tenant from an untrusted request body/header without checking membership.
- Use a dedicated non-superuser, non-BYPASSRLS database role for the API. Table owners and superusers can otherwise bypass row security unless FORCE RLS is effective; superusers still bypass it.
- Connection-pool usage must keep tenant context transaction-local. Do not use session-level SET on pooled connections.
- Company-wide reporting needs a separate, explicitly authorized service path; do not silently bypass RLS.

## Demo seed
Run `database/seeds/001_demo_society.sql` after migrations 001 and 002. It creates synthetic company, plan, Demo Society in Surat, A Wing, three sample flats and one maintenance charge head. It creates no real users or phone numbers.

## Current limitations
RLS policies and seed SQL are committed but have not yet been executed against a PostgreSQL server. API transaction middleware, membership lookup, role authorization, automated migration runner, and RLS integration tests are not implemented yet. Do not load real society data or deploy this as production security until those tests pass.

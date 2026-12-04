#!/usr/bin/env bash
set -Eeuo pipefail

fail() { printf 'NEON PREFLIGHT FAILED: %s\n' "$*" >&2; exit 1; }

[[ -n "${DATABASE_URL:-}" ]] || fail "DATABASE_URL is not set."
[[ "$DATABASE_URL" == postgres://* || "$DATABASE_URL" == postgresql://* ]] || fail "DATABASE_URL must be a PostgreSQL URL."
[[ "$DATABASE_URL" == *"sslmode=require"* || "$DATABASE_URL" == *"sslmode=verify-full"* ]] || fail "Neon connection must include sslmode=require or sslmode=verify-full."
command -v psql >/dev/null 2>&1 || fail "psql is not installed. Install PostgreSQL client tools first."

printf 'Checking PostgreSQL connection (connection string is hidden)...\n'
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -Atqc 'SELECT current_database(), current_user' >/dev/null || fail "Cannot connect to the database."

object_count="$(psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -Atqc "SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname NOT IN ('pg_catalog','information_schema') AND n.nspname NOT LIKE 'pg_toast%' AND c.relkind IN ('r','p','v','m','S','f')")" || fail "Could not inspect database objects."
[[ "$object_count" == "0" ]] || fail "Database is not empty ($object_count user tables/views/sequences found). No migration was run."

printf 'PASS: Neon connection works and no user tables/views/sequences were found.\n'
printf 'This database is eligible for the fresh-database setup only.\n'

#!/usr/bin/env bash
set -Eeuo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PREFLIGHT="$ROOT/scripts/neon-preflight.sh"
MIGRATIONS="$ROOT/database/migrations"
SEED="$ROOT/database/seeds/001_demo_society.sql"
VERIFY="$ROOT/database/tests/neon_post_deploy.sql"

[[ -f "$PREFLIGHT" && -f "$SEED" && -f "$VERIFY" ]] || { echo "Required setup files are missing." >&2; exit 1; }
bash "$PREFLIGHT"

[[ "${CONFIRM_EMPTY_NEON_DB:-}" == "YES" ]] || {
  echo "STOP: Set CONFIRM_EMPTY_NEON_DB=YES only after confirming this is a NEW, EMPTY Neon database." >&2
  exit 1
}

mapfile -t migrations < <(find "$MIGRATIONS" -maxdepth 1 -type f -name '[0-9][0-9][0-9]_*.sql' -print | sort)
[[ "${#migrations[@]}" -eq 11 ]] || {
  echo "STOP: Expected exactly the reviewed migrations 001-011; found ${#migrations[@]}." >&2
  exit 1
}
for expected in 001_initial_schema.sql 002_tenant_rls.sql 003_society_invitations.sql 004_society_upi.sql 005_anonymous_complaints.sql 006_anonymous_complaint_settings.sql 007_member_type_default.sql 008_rebill_and_expense_cancel.sql 009_vehicles_amenities.sql 010_maintenance_reminders.sql 011_polls.sql; do
  found=0
  for file in "${migrations[@]}"; do [[ "${file##*/}" == "$expected" ]] && found=1; done
  [[ "$found" -eq 1 ]] || { echo "STOP: Missing reviewed migration $expected." >&2; exit 1; }
done

echo "Applying reviewed migrations to the confirmed empty database..."
for migration in "${migrations[@]}"; do
  echo "Applying ${migration##*/}"
  psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f "$migration"
done

echo "Creating synthetic Demo Society seed..."
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f "$SEED"

echo "Running post-deployment verification..."
psql "$DATABASE_URL" -X -v ON_ERROR_STOP=1 -f "$VERIFY"

echo "SUCCESS: migrations 001-003, demo seed, and verification completed."
echo "Keep DATABASE_URL private. Do not paste credentials into chat or commit them."

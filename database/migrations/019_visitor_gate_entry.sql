-- Visitor gate-entry compatibility table and vehicle details.
-- Existing visitors table remains the canonical source for photos, audit and approval workflows.
BEGIN;
ALTER TABLE visitors ADD COLUMN IF NOT EXISTS vehicle_number varchar(32);
ALTER TABLE society_invitations ADD COLUMN IF NOT EXISTS display_name varchar(160);
CREATE TABLE IF NOT EXISTS visitor_entries (
  id uuid PRIMARY KEY,
  society_id uuid NOT NULL REFERENCES societies(id) ON DELETE CASCADE,
  unit_id uuid NOT NULL REFERENCES units(id) ON DELETE CASCADE,
  flat_number varchar(32) NOT NULL,
  visitor_name varchar(160) NOT NULL,
  visitor_phone varchar(20) NOT NULL,
  purpose varchar(240) NOT NULL,
  vehicle_number varchar(32),
  status varchar(16) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
  created_by_guard_id uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS visitor_entries_society_created_idx ON visitor_entries(society_id, created_at DESC);
CREATE INDEX IF NOT EXISTS visitor_entries_society_flat_status_idx ON visitor_entries(society_id, unit_id, status);
COMMIT;

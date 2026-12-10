BEGIN;
CREATE TABLE IF NOT EXISTS society_rules (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  title varchar(180) NOT NULL,
  description text NOT NULL,
  category varchar(40) NOT NULL DEFAULT 'General' CHECK (category IN ('Parking','Maintenance','Gate & Security','General')),
  created_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, id)
);
CREATE INDEX IF NOT EXISTS idx_society_rules_tenant_category ON society_rules(society_id, category, created_at DESC);
ALTER TABLE society_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE society_rules FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_isolation ON society_rules;
CREATE POLICY tenant_isolation ON society_rules
  USING (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid)
  WITH CHECK (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid);
GRANT SELECT, INSERT, DELETE ON TABLE society_rules TO society_app;

CREATE TABLE IF NOT EXISTS amenity_bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  amenity_name varchar(120) NOT NULL,
  booking_date date NOT NULL,
  purpose varchar(1000) NOT NULL,
  flat_number varchar(40) NOT NULL,
  resident_name varchar(160) NOT NULL,
  status varchar(12) NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING','APPROVED','REJECTED')),
  created_by uuid NOT NULL REFERENCES users(id),
  reviewed_by uuid REFERENCES users(id),
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, id)
);
CREATE INDEX IF NOT EXISTS idx_amenity_bookings_tenant_date ON amenity_bookings(society_id, booking_date, amenity_name);
CREATE UNIQUE INDEX IF NOT EXISTS uq_amenity_approved_date
  ON amenity_bookings(society_id, lower(amenity_name), booking_date)
  WHERE status = 'APPROVED';
ALTER TABLE amenity_bookings ENABLE ROW LEVEL SECURITY;
ALTER TABLE amenity_bookings FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS tenant_isolation ON amenity_bookings;
CREATE POLICY tenant_isolation ON amenity_bookings
  USING (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid)
  WITH CHECK (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid);
GRANT SELECT, INSERT, UPDATE ON TABLE amenity_bookings TO society_app;
COMMIT;

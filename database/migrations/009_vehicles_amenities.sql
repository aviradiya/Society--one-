-- Society One: vehicles/parking and amenity bookings.
-- Additive and safe to run more than once. No data is removed.
-- Each table is tenant-scoped with the same row-level-security policy as migration 002.
BEGIN;

-- A flat's vehicle and its parking slot. Residents manage their own; the office sees all.
CREATE TABLE IF NOT EXISTS vehicles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  unit_id uuid NOT NULL,
  vehicle_type varchar(20) NOT NULL CHECK (vehicle_type IN ('car','bike','other')),
  number varchar(20) NOT NULL,
  parking_slot varchar(30),
  created_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, id),
  FOREIGN KEY (society_id, unit_id) REFERENCES units(society_id, id)
);
-- One registration number once per society.
CREATE UNIQUE INDEX IF NOT EXISTS uq_vehicles_society_number ON vehicles(society_id, upper(number));
CREATE INDEX IF NOT EXISTS idx_vehicles_society_unit ON vehicles(society_id, unit_id);

-- A bookable facility (clubhouse, hall, terrace). The office creates these.
CREATE TABLE IF NOT EXISTS amenities (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  name varchar(80) NOT NULL,
  description varchar(300),
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, id),
  UNIQUE (society_id, name)
);

-- A flat's booking of an amenity for a date and slot.
CREATE TABLE IF NOT EXISTS amenity_bookings (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  amenity_id uuid NOT NULL,
  unit_id uuid NOT NULL,
  booked_by uuid NOT NULL REFERENCES users(id),
  booking_date date NOT NULL,
  slot varchar(20) NOT NULL CHECK (slot IN ('morning','afternoon','evening','full_day')),
  status varchar(20) NOT NULL DEFAULT 'booked' CHECK (status IN ('booked','cancelled')),
  note varchar(300),
  created_at timestamptz NOT NULL DEFAULT now(),
  FOREIGN KEY (society_id, amenity_id) REFERENCES amenities(society_id, id),
  FOREIGN KEY (society_id, unit_id) REFERENCES units(society_id, id)
);
-- No two live bookings for the same amenity, date and slot; full_day blocks the day on its own.
CREATE UNIQUE INDEX IF NOT EXISTS uq_amenity_booking_slot
  ON amenity_bookings(society_id, amenity_id, booking_date, slot) WHERE status = 'booked';
CREATE INDEX IF NOT EXISTS idx_amenity_bookings_lookup
  ON amenity_bookings(society_id, amenity_id, booking_date) WHERE status = 'booked';

-- Row-level security: same tenant_isolation policy as migration 002, created only when absent.
DO $$
DECLARE t text;
BEGIN
  FOREACH t IN ARRAY ARRAY['vehicles','amenities','amenity_bookings']
  LOOP
    EXECUTE format('ALTER TABLE %I ENABLE ROW LEVEL SECURITY', t);
    EXECUTE format('ALTER TABLE %I FORCE ROW LEVEL SECURITY', t);
    IF NOT EXISTS (SELECT 1 FROM pg_policies WHERE tablename = t AND policyname = 'tenant_isolation') THEN
      EXECUTE format(
        'CREATE POLICY tenant_isolation ON %I USING (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid) WITH CHECK (society_id = nullif(current_setting(''app.current_society_id'', true), '''')::uuid)',
        t
      );
    END IF;
  END LOOP;
END $$;

-- New tables are not covered by the earlier GRANT ... ON ALL TABLES, so grant the API role here.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'society_app') THEN
    GRANT SELECT, INSERT, UPDATE ON vehicles, amenities, amenity_bookings TO society_app;
    GRANT DELETE ON vehicles TO society_app;
  END IF;
END $$;

COMMIT;

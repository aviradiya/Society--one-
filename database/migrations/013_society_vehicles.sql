BEGIN;
CREATE TABLE vehicles (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  unit_id uuid NOT NULL,
  vehicle_number varchar(20) NOT NULL,
  vehicle_type varchar(10) NOT NULL CHECK (vehicle_type IN ('CAR','BIKE','EV')),
  owner_name varchar(160) NOT NULL,
  phone_number varchar(20) NOT NULL,
  created_by uuid NOT NULL REFERENCES users(id),
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (society_id, vehicle_number),
  UNIQUE (society_id, id),
  FOREIGN KEY (society_id, unit_id) REFERENCES units(society_id, id)
);
CREATE INDEX idx_vehicles_society_unit ON vehicles(society_id, unit_id);
CREATE INDEX idx_vehicles_society_flat ON vehicles(society_id, vehicle_number);
ALTER TABLE vehicles ENABLE ROW LEVEL SECURITY;
ALTER TABLE vehicles FORCE ROW LEVEL SECURITY;
CREATE POLICY tenant_isolation ON vehicles
  USING (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid)
  WITH CHECK (society_id = nullif(current_setting('app.current_society_id', true), '')::uuid);
GRANT SELECT, INSERT, DELETE ON TABLE vehicles TO society_app;
COMMIT;

-- Renewal requests from Society Admins to the DigiNest platform team.
BEGIN;
CREATE TABLE IF NOT EXISTS subscription_renewal_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  society_id uuid NOT NULL REFERENCES societies(id),
  requested_by uuid NOT NULL REFERENCES users(id),
  status varchar(20) NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','approved','rejected')),
  message text,
  created_at timestamptz NOT NULL DEFAULT now(),
  resolved_at timestamptz
);
CREATE INDEX IF NOT EXISTS idx_subscription_requests_status ON subscription_renewal_requests(status,created_at DESC);
GRANT SELECT, INSERT, UPDATE ON TABLE subscription_renewal_requests TO society_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO society_app;
COMMIT;

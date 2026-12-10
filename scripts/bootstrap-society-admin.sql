-- Pre-registers a phone number as Society Admin of a society (default: the demo society).
-- Run with the owner connection. Variables: :phone (E.164), :society_id (optional uuid).
-- The person becomes admin after their first OTP login (see SocietyMembershipGuard).
\set ON_ERROR_STOP on
BEGIN;
SELECT COALESCE(NULLIF(:'society_id', ''), (SELECT id::text FROM societies WHERE is_demo ORDER BY created_at LIMIT 1)) AS sid \gset
SELECT set_config('app.current_society_id', :'sid', true) IS NOT NULL AS tenant_set;

INSERT INTO users (firebase_uid, phone_e164, display_name)
VALUES ('pending:' || :'phone', :'phone', 'Society Admin')
ON CONFLICT (phone_e164) DO NOTHING;

INSERT INTO memberships (society_id, user_id, role_id, member_type, status, is_primary, joined_at)
SELECT :'sid'::uuid, u.id, r.id, 'owner', 'active', true, now()
FROM users u JOIN roles r ON r.code = 'society_admin'
WHERE u.phone_e164 = :'phone'
ON CONFLICT (society_id, user_id, role_id) DO UPDATE SET status = 'active';

INSERT INTO audit_logs (society_id, action, entity_type, metadata)
VALUES (:'sid'::uuid, 'admin.bootstrapped', 'membership', jsonb_build_object('phone_last4', right(:'phone', 4)));
COMMIT;

SELECT s.name AS society, s.id AS society_id, r.code AS role, m.status,
       CASE WHEN u.firebase_uid LIKE 'pending:%' THEN 'waiting for first login' ELSE 'linked' END AS account
FROM memberships m JOIN users u ON u.id = m.user_id JOIN roles r ON r.id = m.role_id
JOIN societies s ON s.id = m.society_id
WHERE u.phone_e164 = :'phone' AND m.society_id = :'sid'::uuid;

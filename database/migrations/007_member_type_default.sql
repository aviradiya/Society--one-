-- Society One: fix memberships.member_type default.
-- 001 set DEFAULT 'resident', but the CHECK only allows owner/tenant/family/staff/other,
-- so every membership insert that relied on the default (invitation redemption) failed with a 500.
-- Safe to run more than once.
BEGIN;
ALTER TABLE memberships ALTER COLUMN member_type SET DEFAULT 'other';
COMMIT;

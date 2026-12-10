-- Ensure the platform-level SUPER_ADMIN role is present.
-- Platform privileges are granted by a matching active row in platform_admins;
-- society memberships remain tenant-scoped and are not used for platform access.
BEGIN;
INSERT INTO roles (code, name)
VALUES ('super_admin', 'Super Admin')
ON CONFLICT (code) DO UPDATE SET name = EXCLUDED.name;
COMMIT;

-- Run with psql as the database owner AFTER migrations 011 and 012.
-- The phone number is prompted at runtime; no personal phone or Firebase UID is committed.
-- The account must have signed in once so its verified Firebase UID exists in users.
\set ON_ERROR_STOP on
\prompt admin_phone 'Super Admin verified phone (E.164, e.g. +91...): '
SELECT EXISTS (
  SELECT 1 FROM users
  WHERE phone_e164 = :'admin_phone' AND status = 'active'
) AS admin_found \gset
\if :admin_found
  INSERT INTO platform_admins (firebase_uid, status)
  SELECT firebase_uid, 'active'
  FROM users
  WHERE phone_e164 = :'admin_phone' AND status = 'active'
  ON CONFLICT (firebase_uid) DO UPDATE SET status = 'active';
  \echo 'SUPER_ADMIN access granted to the verified account.'
\else
  \echo 'No active DigiNest user found for that phone. Sign in with Firebase OTP once, then rerun this script.'
  \quit 3
\endif

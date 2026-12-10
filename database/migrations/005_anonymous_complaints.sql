-- Society One: anonymous complaints.
-- When is_anonymous is true the API never shows the complainant's name, phone or flat to anyone
-- except the complainant (not to other residents, the committee or the Society Admin).
-- created_by is still stored so the person can follow their complaint and get replies.
-- Additive only, safe to run more than once on an existing database.
BEGIN;
ALTER TABLE complaints ADD COLUMN IF NOT EXISTS is_anonymous boolean NOT NULL DEFAULT false;
COMMIT;

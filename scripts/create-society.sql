-- Add a NEW CUSTOMER society. Run with the owner connection.
-- Variables: :name, :city, :state. Prints the new society id.
\set ON_ERROR_STOP on
BEGIN;
INSERT INTO companies(name, slug, status) VALUES ('Society One', 'society-one', 'active')
ON CONFLICT (slug) DO NOTHING;
INSERT INTO societies(company_id, name, slug, city, state, status, is_demo)
SELECT c.id, :'name',
       left(regexp_replace(lower(:'name' || '-' || :'city'), '[^a-z0-9]+', '-', 'g'), 100) || '-' || substr(md5(random()::text), 1, 6),
       :'city', :'state', 'active', false
FROM companies c WHERE c.slug = 'society-one'
RETURNING id AS new_society_id \gset
COMMIT;
SELECT :'new_society_id' AS "SOCIETY_ID";

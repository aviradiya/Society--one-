-- Synthetic demo data only. Safe to re-run on the same empty/demo database.
-- Do not use real resident names, phone numbers, or payment details.
BEGIN;
INSERT INTO companies(name,slug,status)
VALUES ('Society One Demo Company','society-one-demo','active')
ON CONFLICT (slug) DO NOTHING;

INSERT INTO plans(code,name,monthly_price_paise,features)
VALUES ('demo','Demo Plan',0,'{"demo":true,"maxSocieties":1}'::jsonb)
ON CONFLICT (code) DO NOTHING;

INSERT INTO societies(company_id,name,slug,city,state,status,is_demo)
SELECT c.id,'Demo Society','demo-society','Surat','Gujarat','pilot',true
FROM companies c WHERE c.slug='society-one-demo'
ON CONFLICT (company_id,slug) DO NOTHING;

-- Establish tenant context before inserting RLS-protected society records.
SELECT set_config('app.current_society_id', id::text, true)
FROM societies WHERE slug='demo-society';

INSERT INTO subscriptions(company_id,society_id,plan_id,status)
SELECT s.company_id,s.id,p.id,'trial'
FROM societies s CROSS JOIN plans p
WHERE s.slug='demo-society' AND p.code='demo'
AND NOT EXISTS (SELECT 1 FROM subscriptions x WHERE x.society_id=s.id AND x.plan_id=p.id);

INSERT INTO blocks(society_id,name,sort_order)
SELECT id,v.name,v.sort_order
FROM societies
CROSS JOIN (VALUES ('A Wing',1),('B Wing',2)) AS v(name,sort_order)
WHERE slug='demo-society'
ON CONFLICT (society_id,name) DO NOTHING;

INSERT INTO units(society_id,block_id,unit_number,floor_number,area_sqft)
SELECT s.id,b.id,v.unit_number,v.floor_number,v.area_sqft
FROM societies s
CROSS JOIN (VALUES ('A Wing','A-101',1,850.00),('A Wing','A-102',1,920.00),('A Wing','A-201',2,850.00),('B Wing','B-101',1,850.00),('B Wing','B-102',1,920.00)) AS v(block_name,unit_number,floor_number,area_sqft)
JOIN blocks b ON b.society_id=s.id AND b.name=v.block_name
WHERE s.slug='demo-society'
ON CONFLICT (society_id,unit_number) DO NOTHING;

INSERT INTO charge_heads(society_id,name,calculation_method,default_amount_paise)
SELECT id,'Monthly Maintenance','fixed',150000 FROM societies WHERE slug='demo-society'
ON CONFLICT (society_id,name) DO NOTHING;
COMMIT;

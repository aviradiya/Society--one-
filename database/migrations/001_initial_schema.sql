-- Society One initial PostgreSQL schema
-- Development only: apply to a new, empty database. Money is integer paise.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgcrypto;
CREATE TABLE companies (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), name varchar(160) NOT NULL,
 slug varchar(100) NOT NULL UNIQUE, status varchar(20) NOT NULL DEFAULT 'active'
 CHECK(status IN ('active','suspended')), created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE plans (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(40) NOT NULL UNIQUE,
 name varchar(100) NOT NULL, monthly_price_paise bigint NOT NULL DEFAULT 0 CHECK(monthly_price_paise>=0),
 features jsonb NOT NULL DEFAULT '{}'::jsonb, is_active boolean NOT NULL DEFAULT true
);
CREATE TABLE societies (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), company_id uuid NOT NULL REFERENCES companies(id),
 name varchar(180) NOT NULL, slug varchar(120) NOT NULL, address text, city varchar(100),
 state varchar(100) DEFAULT 'Gujarat', country_code char(2) NOT NULL DEFAULT 'IN',
 timezone varchar(60) NOT NULL DEFAULT 'Asia/Kolkata',
 status varchar(20) NOT NULL DEFAULT 'pilot' CHECK(status IN ('pilot','active','suspended','archived')),
 is_demo boolean NOT NULL DEFAULT false, created_at timestamptz NOT NULL DEFAULT now(),
 UNIQUE(company_id,slug), UNIQUE(id,company_id)
);
CREATE TABLE subscriptions (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), company_id uuid NOT NULL REFERENCES companies(id),
 society_id uuid NOT NULL REFERENCES societies(id), plan_id uuid NOT NULL REFERENCES plans(id),
 status varchar(20) NOT NULL DEFAULT 'trial' CHECK(status IN ('trial','active','past_due','cancelled','expired')),
 starts_at timestamptz NOT NULL DEFAULT now(), ends_at timestamptz
);
CREATE TABLE blocks (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 name varchar(80) NOT NULL, sort_order integer NOT NULL DEFAULT 0,
 UNIQUE(society_id,name), UNIQUE(society_id,id)
);
CREATE TABLE units (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 block_id uuid, unit_number varchar(40) NOT NULL, floor_number integer,
 area_sqft numeric(12,2) CHECK(area_sqft IS NULL OR area_sqft>0),
 status varchar(20) NOT NULL DEFAULT 'active' CHECK(status IN ('active','inactive')),
 UNIQUE(society_id,unit_number), UNIQUE(society_id,id),
 FOREIGN KEY(society_id,block_id) REFERENCES blocks(society_id,id)
);
CREATE TABLE users (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), firebase_uid varchar(128) NOT NULL UNIQUE,
 phone_e164 varchar(20) NOT NULL UNIQUE, display_name varchar(160), email varchar(254),
 status varchar(20) NOT NULL DEFAULT 'active' CHECK(status IN ('active','blocked')),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE roles (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), code varchar(40) NOT NULL UNIQUE, name varchar(80) NOT NULL
);
INSERT INTO roles(code,name) VALUES
 ('company_admin','Company Admin'),('society_admin','Society Admin'),
 ('committee_member','Committee Member'),('resident','Resident'),('guard','Guard');
CREATE TABLE memberships (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 user_id uuid NOT NULL REFERENCES users(id), unit_id uuid, role_id uuid NOT NULL REFERENCES roles(id),
 member_type varchar(20) NOT NULL DEFAULT 'resident'
 CHECK(member_type IN ('owner','tenant','family','staff','other')),
 status varchar(20) NOT NULL DEFAULT 'active' CHECK(status IN ('invited','active','inactive','blocked')),
 is_primary boolean NOT NULL DEFAULT false, joined_at timestamptz,
 UNIQUE(society_id,user_id,role_id),
 FOREIGN KEY(society_id,unit_id) REFERENCES units(society_id,id)
);
CREATE INDEX idx_memberships_user_status ON memberships(user_id,status);
CREATE INDEX idx_memberships_society_role ON memberships(society_id,role_id,status);
CREATE TABLE charge_heads (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 name varchar(120) NOT NULL, calculation_method varchar(20) NOT NULL DEFAULT 'fixed'
 CHECK(calculation_method IN ('fixed','per_sqft','custom')),
 default_amount_paise bigint NOT NULL DEFAULT 0 CHECK(default_amount_paise>=0),
 is_active boolean NOT NULL DEFAULT true, UNIQUE(society_id,name), UNIQUE(society_id,id)
);
CREATE TABLE invoices (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 unit_id uuid NOT NULL, invoice_number varchar(60) NOT NULL, billing_period date NOT NULL,
 issue_date date NOT NULL DEFAULT CURRENT_DATE, due_date date NOT NULL,
 subtotal_paise bigint NOT NULL CHECK(subtotal_paise>=0), late_fee_paise bigint NOT NULL DEFAULT 0 CHECK(late_fee_paise>=0),
 total_paise bigint NOT NULL CHECK(total_paise>=0),
 status varchar(20) NOT NULL DEFAULT 'issued' CHECK(status IN ('draft','issued','part_paid','paid','overdue','void')),
 UNIQUE(society_id,id), UNIQUE(society_id,invoice_number), UNIQUE(society_id,unit_id,billing_period),
 FOREIGN KEY(society_id,unit_id) REFERENCES units(society_id,id)
);
CREATE TABLE invoice_items (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL,
 invoice_id uuid NOT NULL, charge_head_id uuid, description varchar(180) NOT NULL,
 quantity numeric(12,2) NOT NULL DEFAULT 1 CHECK(quantity>0),
 unit_amount_paise bigint NOT NULL CHECK(unit_amount_paise>=0), amount_paise bigint NOT NULL CHECK(amount_paise>=0),
 FOREIGN KEY(society_id,invoice_id) REFERENCES invoices(society_id,id),
 FOREIGN KEY(society_id,charge_head_id) REFERENCES charge_heads(society_id,id)
);
CREATE TABLE payments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 invoice_id uuid, amount_paise bigint NOT NULL CHECK(amount_paise>0),
 method varchar(20) NOT NULL CHECK(method IN ('upi','cash','cheque','gateway','bank_transfer','other')),
 status varchar(20) NOT NULL DEFAULT 'pending' CHECK(status IN ('pending','claimed','verified','failed','refunded')),
 gateway_name varchar(60), gateway_order_id varchar(160), gateway_payment_id varchar(160),
 utr_reference varchar(100), idempotency_key varchar(160), received_at timestamptz,
 verified_by uuid REFERENCES users(id), created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(society_id,id),
 FOREIGN KEY(society_id,invoice_id) REFERENCES invoices(society_id,id), UNIQUE(society_id,idempotency_key)
);
CREATE TABLE ledger_entries (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 unit_id uuid, payment_id uuid, entry_type varchar(20) NOT NULL CHECK(entry_type IN ('debit','credit','reversal')),
 amount_paise bigint NOT NULL CHECK(amount_paise>0), description text NOT NULL,
 reverses_entry_id uuid REFERENCES ledger_entries(id), created_by uuid REFERENCES users(id),
 created_at timestamptz NOT NULL DEFAULT now(),
 FOREIGN KEY(society_id,unit_id) REFERENCES units(society_id,id),
 FOREIGN KEY(society_id,payment_id) REFERENCES payments(society_id,id)
);
CREATE TABLE expenses (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 category varchar(100) NOT NULL, description text NOT NULL, amount_paise bigint NOT NULL CHECK(amount_paise>0),
 expense_date date NOT NULL, vendor_name varchar(160), created_by uuid REFERENCES users(id),
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE visitors (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 unit_id uuid, visitor_name varchar(160) NOT NULL, phone_e164 varchar(20), visitor_type varchar(30) NOT NULL DEFAULT 'guest',
 purpose varchar(240), photo_object_key text,
 approval_status varchar(20) NOT NULL DEFAULT 'pending' CHECK(approval_status IN ('pending','approved','rejected','not_required')),
 entry_at timestamptz NOT NULL DEFAULT now(), exit_at timestamptz,
 entered_by uuid REFERENCES users(id), decided_by uuid REFERENCES users(id), decided_at timestamptz,
 FOREIGN KEY(society_id,unit_id) REFERENCES units(society_id,id)
);
CREATE TABLE visitor_passes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 unit_id uuid, pass_code_hash varchar(128) NOT NULL, expires_at timestamptz NOT NULL,
 redeemed_at timestamptz, redeemed_by uuid REFERENCES users(id), created_by uuid REFERENCES users(id),
 created_at timestamptz NOT NULL DEFAULT now(), FOREIGN KEY(society_id,unit_id) REFERENCES units(society_id,id)
);
CREATE TABLE complaints (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 unit_id uuid, title varchar(180) NOT NULL, description text NOT NULL, category varchar(80) NOT NULL,
 status varchar(20) NOT NULL DEFAULT 'open' CHECK(status IN ('open','assigned','in_progress','resolved','closed','reopened')),
 priority varchar(20) NOT NULL DEFAULT 'normal' CHECK(priority IN ('low','normal','high','urgent')),
 created_by uuid NOT NULL REFERENCES users(id), assigned_to uuid REFERENCES users(id),
 due_at timestamptz, resolved_at timestamptz, created_at timestamptz NOT NULL DEFAULT now(),
 updated_at timestamptz NOT NULL DEFAULT now(), UNIQUE(society_id,id), FOREIGN KEY(society_id,unit_id) REFERENCES units(society_id,id)
);
CREATE TABLE complaint_comments (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 complaint_id uuid NOT NULL, author_id uuid NOT NULL REFERENCES users(id), body text NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(), FOREIGN KEY(society_id,complaint_id) REFERENCES complaints(society_id,id)
);
CREATE TABLE notices (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 title varchar(180) NOT NULL, body text NOT NULL, priority varchar(20) NOT NULL DEFAULT 'normal'
 CHECK(priority IN ('normal','important','emergency')), published_at timestamptz, expires_at timestamptz,
 created_by uuid NOT NULL REFERENCES users(id), created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE polls (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 title varchar(180) NOT NULL, description text, options jsonb NOT NULL,
 starts_at timestamptz NOT NULL, ends_at timestamptz NOT NULL, created_by uuid NOT NULL REFERENCES users(id),
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(society_id,id), CHECK(ends_at>starts_at)
);
CREATE TABLE poll_votes (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 poll_id uuid NOT NULL, user_id uuid NOT NULL REFERENCES users(id), option_key varchar(80) NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(poll_id,user_id),
 FOREIGN KEY(society_id,poll_id) REFERENCES polls(society_id,id)
);
CREATE TABLE user_devices (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), user_id uuid NOT NULL REFERENCES users(id),
 platform varchar(20) NOT NULL CHECK(platform IN ('android','ios','web')), fcm_token text NOT NULL UNIQUE,
 last_seen_at timestamptz NOT NULL DEFAULT now(), created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE file_metadata (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid NOT NULL REFERENCES societies(id),
 owner_user_id uuid REFERENCES users(id), object_key text NOT NULL, content_type varchar(120),
 size_bytes bigint CHECK(size_bytes IS NULL OR size_bytes>=0), purpose varchar(60) NOT NULL,
 created_at timestamptz NOT NULL DEFAULT now(), UNIQUE(society_id,object_key)
);
CREATE TABLE audit_logs (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), society_id uuid REFERENCES societies(id),
 actor_user_id uuid REFERENCES users(id), action varchar(100) NOT NULL, entity_type varchar(80) NOT NULL,
 entity_id uuid, request_id varchar(100), ip_address inet, metadata jsonb NOT NULL DEFAULT '{}'::jsonb,
 created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX idx_invoices_due ON invoices(society_id,status,due_date);
CREATE INDEX idx_visitors_society_entry ON visitors(society_id,entry_at DESC);
CREATE INDEX idx_complaints_society_status ON complaints(society_id,status,created_at DESC);
CREATE INDEX idx_audit_society_created ON audit_logs(society_id,created_at DESC);
COMMIT;

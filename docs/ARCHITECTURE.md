# Society One — Foundation Architecture

## Tenant isolation
Every society-owned table carries `society_id`. API authorization must derive permitted society IDs from the authenticated user's memberships. Never trust a society ID supplied by the client. Composite foreign keys prevent cross-society references for core relationships.

Before production, add PostgreSQL Row-Level Security (RLS) policies or enforce equivalent transaction-scoped tenant isolation in the data layer and test cross-tenant access denial.

## Money and accounting
All money is integer paise. Invoice generation must be idempotent per society, unit and billing period. Payments are not marked verified from a client callback; only a verified gateway webhook or authorized manual verification can do that. Corrections use reversal ledger entries, not destructive edits.

## Authentication
Firebase Phone Auth is the OTP provider. NestJS must verify Firebase ID tokens with Firebase Admin SDK and resolve local `users` + `memberships`. Firebase is not the business database.

## Privacy
Visitor OTP SMS is not part of the planned visitor workflow. Guard records visitor details; resident receives push approval. Visitor photos should be private object storage and access limited to the relevant flat and authorized guard/admin roles.

## Demo pilot
Create one clearly marked `is_demo=true` society with synthetic names, phone numbers and transactions only. Never seed real customer data into demo.

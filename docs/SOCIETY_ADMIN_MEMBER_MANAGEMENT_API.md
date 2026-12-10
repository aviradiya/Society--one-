# Society One — Society Admin member management API

All routes below require a Firebase ID token in `Authorization: Bearer <token>` and an `X-Society-Id` header. The backend verifies active membership before controller execution. Member directory and invitation administration require the resolved membership role to be `society_admin`.

## Member directory

`GET /society/invitations/members?page=1&pageSize=25&search=A-101`

Returns a paginated directory containing membership ID, user ID, display name, verified phone, role, unit number, membership status, and join date. Search matches name, phone, unit number, or role. Page size is capped at 100.

## Create invitation

`POST /society/invitations`

JSON body:
```json
{
  "phoneE164": "+919876543210",
  "roleCode": "resident",
  "unitId": "optional-unit-uuid",
  "expiresInDays": 7
}
```

Allowed role codes for Society Admin invitations: `resident`, `committee_member`, `guard`. The unit, when supplied, must belong to the active society. The raw high-entropy invitation secret is returned once and only its SHA-256 hash is stored.

## Revoke invitation

`DELETE /society/invitations/:invitationId`

Only pending, unused invitations can be revoked.

## Redeem invitation

`POST /society/invitations/redeem`

Requires Firebase phone authentication and the invitation secret:
```json
{ "secret": "one-time-secret-from-admin" }
```

The verified Firebase phone claim must exactly match the invited E.164 phone. The API creates/links the user and membership and consumes the invitation atomically.

## Important deployment notes

- Configure NestJS throttling at the application edge for create and redeem routes before public launch.
- Do not log invitation secrets or return them again after initial creation.
- The invitations table intentionally uses a narrowly scoped token-hash lookup before tenant RLS context can be established; no general invitation read/list route is exposed.
- PostgreSQL migrations and end-to-end integration tests against a non-superuser, non-BYPASSRLS database role are still required before production.
- No SMS/WhatsApp delivery, Flutter UI, or admin web UI is included yet.

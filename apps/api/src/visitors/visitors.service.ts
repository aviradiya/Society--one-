import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { PhotoStorageService, UploadedPhoto, validatePhoto } from './photo-storage.service';
import { createHash, randomInt, randomUUID } from 'crypto';
import { PoolClient } from 'pg';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  TenantContext, assertUuid, isManagement, oneOf, optionalIsoDate, optionalText, pagination, requireRole, requiredText,
} from '../common/tenant-request';

export const VISITOR_TYPES = ['guest', 'delivery', 'cab', 'service', 'other'] as const;
export const APPROVAL_STATUSES = ['pending', 'approved', 'rejected', 'not_required'] as const;
const GATE_ROLES = ['guard', 'society_admin', 'committee_member'] as const;
const PHONE_RE = /^\+[1-9]\d{7,14}$/;
const MAX_PASS_HOURS = 72;
/** The gate's "waiting or inside" list hides entries older than this, so forgotten exits don't pile up. */
const GATE_LIST_HOURS = 24;

/** Accepts what a guard types: 9876543210, 98765 43210, 919876543210 or +91 98765-43210. */
export function normalizeIndianPhone(value: string) {
  const digits = value.replace(/[\s-]/g, '');
  if (/^[6-9]\d{9}$/.test(digits)) return `+91${digits}`;
  if (/^91[6-9]\d{9}$/.test(digits)) return `+${digits}`;
  return digits;
}

/** Pass codes are 6 digits for easy typing at the gate; only a society-salted hash is stored. */
export function hashPassCode(societyId: string, code: string) {
  return createHash('sha256').update(`${societyId}:${code}`).digest('hex');
}

const VISITOR_COLUMNS = `v.id AS "visitorId", v.visitor_name AS "visitorName", v.phone_e164 AS "phone",
  v.visitor_type AS "visitorType", v.purpose, v.vehicle_number AS "vehicleNumber", v.unit_id AS "unitId", un.unit_number AS "unitNumber",
  v.approval_status AS "approvalStatus", v.entry_at AS "entryAt", v.exit_at AS "exitAt",
  v.decided_at AS "decidedAt", gu.display_name AS "enteredByName", (v.photo_object_key IS NOT NULL) AS "hasPhoto",
  CASE WHEN v.photo_object_key IS NOT NULL THEN '/society/visitors/' || v.id || '/photo' ELSE NULL END AS "photoUrl"`;

@Injectable()
export class VisitorsService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
    @Optional() private readonly photos?: PhotoStorageService,
  ) {}

  /** Gate staff and the office see every visitor; a resident sees only visitors for their own flat. */
  async list(ctx: TenantContext, query: { status?: string; date?: string; inside?: string; mine?: string; page?: string; pageSize?: string }) {
    const { page, pageSize, offset } = pagination(query.page, query.pageSize, 50);
    const status = query.status ? oneOf(query.status, APPROVAL_STATUSES, 'status') : null;
    const date = optionalIsoDate(query.date, 'date');
    // mine=true: only my own flat, even for office/gate roles (e.g. a Society Admin who lives in a flat).
    const mine = query.mine === 'true';
    const gateView = GATE_ROLES.includes(ctx.membership.role as typeof GATE_ROLES[number]) && !mine;
    if (!gateView && !ctx.membership.unitId) return { items: [], page, pageSize };
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT ${VISITOR_COLUMNS}
         FROM visitors v
         LEFT JOIN units un ON un.id = v.unit_id AND un.society_id = v.society_id
         LEFT JOIN users gu ON gu.id = v.entered_by
         WHERE v.society_id = $1
           AND ($2::boolean OR v.unit_id = $3::uuid)
           AND ($4::text IS NULL OR v.approval_status = $4)
           AND ($5::date IS NULL OR (v.entry_at AT TIME ZONE 'Asia/Kolkata')::date = $5::date)
           AND (NOT $6::boolean OR (v.exit_at IS NULL AND v.entry_at > now() - make_interval(hours => ${GATE_LIST_HOURS})))
         ORDER BY v.entry_at DESC
         LIMIT $7 OFFSET $8`,
        [ctx.societyId, gateView, ctx.membership.unitId, status, date, query.inside === 'true', pageSize, offset],
      );
      return { items: result.rows, page, pageSize };
    });
  }

  /**
   * Guard records anyone arriving at the gate (guest, worker, delivery…): name, mobile, work,
   * flat and a photo. The flat owner gets the details and must approve before entry.
   */
  async recordEntry(ctx: TenantContext, body: Record<string, unknown>, photo?: UploadedPhoto) {
    requireRole(ctx, GATE_ROLES, 'Only gate staff can record visitors');
    const visitorName = requiredText(body.visitorName, 'Visitor name', 160);
    const phone = normalizeIndianPhone(requiredText(body.phone, 'Mobile number', 20));
    if (!PHONE_RE.test(phone)) throw new BadRequestException('Mobile number must be in +91XXXXXXXXXX format');
    const visitorType = oneOf(body.visitorType, VISITOR_TYPES, 'visitorType', 'guest');
    const purpose = requiredText(body.purpose, 'Work / purpose', 240);
    const unitId = assertUuid(body.unitId, 'unitId');
    const vehicleNumber = optionalText(body.vehicleNumber, 'vehicleNumber', 32);
    const photoType = validatePhoto(photo);

    const visitorId = randomUUID();
    let photoKey: string | null = null;
    if (photo && photoType && this.photos?.enabled) {
      photoKey = `societies/${ctx.societyId}/visitors/${visitorId}.${photoType.split('/')[1]}`;
      await this.photos.save(photoKey, photo.buffer, photoType);
    }
    let saved: { visitorId: string; approvalStatus: string; entryAt: string; unitNumber: string };
    try {
      saved = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        const unitNumber = await this.assertActiveUnit(client, ctx.societyId, unitId);
        const result = await client.query(
          `INSERT INTO visitors (id, society_id, unit_id, visitor_name, phone_e164, visitor_type, purpose, vehicle_number, photo_object_key, approval_status, entered_by)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,'pending',$10)
           RETURNING id AS "visitorId", approval_status AS "approvalStatus", entry_at AS "entryAt"`,
          [visitorId, ctx.societyId, unitId, visitorName, phone, visitorType, purpose, vehicleNumber, photoKey, ctx.membership.userId],
        );
        await client.query(
          `INSERT INTO visitor_entries (id, society_id, unit_id, flat_number, visitor_name, visitor_phone, purpose, vehicle_number, status, created_by_guard_id, created_at)
           VALUES ($1,$2,$3,$4,$5,$6,$7,$8,'PENDING',$9,now())`,
          [visitorId, ctx.societyId, unitId, unitNumber, visitorName, phone, purpose, vehicleNumber, ctx.membership.userId],
        );
        if (photoKey && photo) {
          await client.query(
            `INSERT INTO file_metadata (society_id, owner_user_id, object_key, content_type, size_bytes, purpose)
             VALUES ($1,$2,$3,$4,$5,'visitor_photo')`,
            [ctx.societyId, ctx.membership.userId, photoKey, photoType, photo.buffer.length],
          );
        }
        await writeAudit(client, ctx.societyId, ctx.membership.userId, 'visitor.recorded', 'visitor', visitorId, { visitorType, photo: Boolean(photoKey) });
        return { ...result.rows[0], unitNumber };
      });
    } catch (error) {
      if (photoKey) await this.photos?.remove(photoKey);
      throw error;
    }
    void this.notifications?.notify(ctx.societyId, { kind: 'unit', unitId }, {
      title: 'Visitor at the Gate',
      body: `${visitorName} (${purpose}) is waiting at the gate for Flat ${saved.unitNumber ?? unitId}.`,
      data: { type: 'visitor', id: visitorId },
    });
    return { ...saved, photoSaved: Boolean(photoKey), photoUrl: photoKey ? `/society/visitors/${visitorId}/photo` : null };
  }

  /** One visitor's details, for the approval screen. */
  async get(ctx: TenantContext, visitorId: string) {
    assertUuid(visitorId, 'visitorId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT ${VISITOR_COLUMNS}
         FROM visitors v
         LEFT JOIN units un ON un.id = v.unit_id AND un.society_id = v.society_id
         LEFT JOIN users gu ON gu.id = v.entered_by
         WHERE v.society_id = $1 AND v.id = $2`,
        [ctx.societyId, visitorId],
      );
      const row = result.rows[0];
      if (!row || !this.canSee(ctx, row.unitId)) throw new NotFoundException('Visitor not found');
      return row;
    });
  }

  /** Photo bytes, only for the visitor's flat, the gate team and the office. */
  async photo(ctx: TenantContext, visitorId: string) {
    assertUuid(visitorId, 'visitorId');
    const row = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT unit_id AS "unitId", photo_object_key AS "photoKey" FROM visitors WHERE society_id = $1 AND id = $2`,
        [ctx.societyId, visitorId],
      );
      return result.rows[0] as { unitId: string | null; photoKey: string | null } | undefined;
    });
    if (!row || !this.canSee(ctx, row.unitId) || !row.photoKey || !this.photos?.enabled) throw new NotFoundException('Photo not found');
    return this.photos.read(row.photoKey);
  }

  private canSee(ctx: TenantContext, unitId: string | null) {
    return GATE_ROLES.includes(ctx.membership.role as typeof GATE_ROLES[number])
      || (ctx.membership.unitId !== null && unitId === ctx.membership.unitId);
  }

  /** A resident of the visitor's flat (or the office) approves or rejects a pending visitor. */
  async decide(ctx: TenantContext, visitorId: string, body: Record<string, unknown>) {
    assertUuid(visitorId, 'visitorId');
    const decision = oneOf(body.decision, ['approved', 'rejected'] as const, 'decision');
    if (ctx.membership.role === 'guard') throw new ForbiddenException('Gate staff cannot approve their own entries');
    const decided = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const found = await client.query(
        `SELECT unit_id AS "unitId", approval_status AS "approvalStatus", visitor_name AS "visitorName",
                exit_at IS NOT NULL AS "gone", entry_at < now() - make_interval(hours => ${GATE_LIST_HOURS}) AS "stale"
         FROM visitors WHERE society_id = $1 AND id = $2 FOR UPDATE`,
        [ctx.societyId, visitorId],
      );
      const visitor = found.rows[0] as { unitId: string | null; approvalStatus: string; visitorName: string; gone: boolean; stale: boolean } | undefined;
      const allowed = visitor && (isManagement(ctx) || (ctx.membership.unitId !== null && visitor.unitId === ctx.membership.unitId));
      if (!visitor || !allowed) throw new NotFoundException('Visitor not found');
      if (visitor.approvalStatus !== 'pending') throw new ConflictException(`Visitor is already ${visitor.approvalStatus}`);
      // Sent back by the guard, or waiting for over a day: deciding now would only confuse the gate.
      if (visitor.gone) throw new ConflictException('This visitor has already left the gate');
      if (visitor.stale) throw new ConflictException('This request is more than a day old. Ask the guard to make a new entry.');
      const result = await client.query(
        `UPDATE visitors SET approval_status = $3, decided_by = $4, decided_at = now()
         WHERE society_id = $1 AND id = $2
         RETURNING id AS "visitorId", approval_status AS "approvalStatus", decided_at AS "decidedAt"`,
        [ctx.societyId, visitorId, decision, ctx.membership.userId],
      );
      await client.query('UPDATE visitor_entries SET status = $3 WHERE society_id = $1 AND id = $2', [ctx.societyId, visitorId, decision.toUpperCase()]);
      await writeAudit(client, ctx.societyId, ctx.membership.userId, `visitor.${decision}`, 'visitor', visitorId);
      return { ...result.rows[0], visitorName: visitor.visitorName };
    });
    void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['guard'] }, {
      title: decision === 'approved' ? 'Approved: let the visitor in' : 'Denied: do not let the visitor in',
      body: `${decided.visitorName}: ${decision === 'approved' ? 'the flat has approved the entry' : 'the flat has denied the entry'}`,
      data: { type: 'visitor', id: visitorId },
    });
    return decided;
  }

  async markExit(ctx: TenantContext, visitorId: string) {
    requireRole(ctx, GATE_ROLES, 'Only gate staff can mark exit');
    assertUuid(visitorId, 'visitorId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE visitors SET exit_at = now()
         WHERE society_id = $1 AND id = $2 AND exit_at IS NULL
         RETURNING id AS "visitorId", exit_at AS "exitAt"`,
        [ctx.societyId, visitorId],
      );
      if (!result.rowCount) throw new NotFoundException('Visitor not found or already exited');
      return result.rows[0];
    });
  }

  /** Resident pre-approves an expected guest. The plain code is returned once only. */
  async createPass(ctx: TenantContext, body: Record<string, unknown>) {
    if (!ctx.membership.unitId) throw new ForbiddenException('Only members linked to a flat can create guest passes');
    if (ctx.membership.role === 'guard') throw new ForbiddenException('Gate staff cannot create guest passes');
    const hours = body.validHours === undefined ? 24 : Number(body.validHours);
    if (!Number.isInteger(hours) || hours < 1 || hours > MAX_PASS_HOURS) {
      throw new BadRequestException(`validHours must be between 1 and ${MAX_PASS_HOURS}`);
    }
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      for (let attempt = 0; attempt < 5; attempt += 1) {
        const code = String(randomInt(0, 1_000_000)).padStart(6, '0');
        const hash = hashPassCode(ctx.societyId, code);
        const clash = await client.query(
          `SELECT 1 FROM visitor_passes WHERE society_id = $1 AND pass_code_hash = $2 AND redeemed_at IS NULL AND expires_at > now()`,
          [ctx.societyId, hash],
        );
        if (clash.rowCount) continue;
        const result = await client.query(
          `INSERT INTO visitor_passes (society_id, unit_id, pass_code_hash, expires_at, created_by)
           VALUES ($1,$2,$3, now() + make_interval(hours => $4::int), $5)
           RETURNING id AS "passId", expires_at AS "expiresAt"`,
          [ctx.societyId, ctx.membership.unitId, hash, hours, ctx.membership.userId],
        );
        await writeAudit(client, ctx.societyId, ctx.membership.userId, 'visitor_pass.created', 'visitor_pass', result.rows[0].passId, { hours });
        return { ...result.rows[0], code };
      }
      throw new ConflictException('Could not generate a unique pass code; please try again');
    });
  }

  /** Guard enters the code shown by the guest; a valid pass creates an already-approved visitor entry. */
  async redeemPass(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, GATE_ROLES, 'Only gate staff can redeem passes');
    const code = typeof body.code === 'string' ? body.code.trim() : '';
    if (!/^\d{6}$/.test(code)) throw new BadRequestException('Pass code must be 6 digits');
    const visitorName = requiredText(body.visitorName, 'Visitor name', 160);
    const rawPhone = optionalText(body.phone, 'Phone', 20);
    const phone = rawPhone ? normalizeIndianPhone(rawPhone) : rawPhone;
    if (phone && !PHONE_RE.test(phone)) throw new BadRequestException('Phone must be in +91XXXXXXXXXX format');
    const entered = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const pass = await client.query(
        `SELECT id, unit_id AS "unitId" FROM visitor_passes
         WHERE society_id = $1 AND pass_code_hash = $2 AND redeemed_at IS NULL AND expires_at > now()
         FOR UPDATE`,
        [ctx.societyId, hashPassCode(ctx.societyId, code)],
      );
      if (!pass.rowCount) throw new NotFoundException('Pass is invalid, expired or already used');
      const { id: passId, unitId } = pass.rows[0] as { id: string; unitId: string };
      await client.query(
        `UPDATE visitor_passes SET redeemed_at = now(), redeemed_by = $3 WHERE society_id = $1 AND id = $2`,
        [ctx.societyId, passId, ctx.membership.userId],
      );
      const visitor = await client.query(
        `INSERT INTO visitors (society_id, unit_id, visitor_name, phone_e164, visitor_type, purpose, approval_status, entered_by, decided_at)
         VALUES ($1,$2,$3,$4,'guest','Pre-approved pass','approved',$5, now())
         RETURNING id AS "visitorId", unit_id AS "unitId", approval_status AS "approvalStatus", entry_at AS "entryAt"`,
        [ctx.societyId, unitId, visitorName, phone, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'visitor_pass.redeemed', 'visitor_pass', passId, { visitorId: visitor.rows[0].visitorId });
      return visitor.rows[0];
    });
    void this.notifications?.notify(ctx.societyId, { kind: 'unit', unitId: entered.unitId }, {
      title: `${visitorName} has arrived`, body: 'Entered using your guest pass', data: { type: 'visitor', id: entered.visitorId },
    });
    return entered;
  }

  private async assertActiveUnit(client: PoolClient, societyId: string, unitId: string): Promise<string> {
    const unit = await client.query(`SELECT unit_number FROM units WHERE society_id = $1 AND id = $2 AND status = 'active'`, [societyId, unitId]);
    if (!unit.rowCount) throw new BadRequestException('Flat is not active in this society');
    return String(unit.rows[0].unit_number);
  }
}

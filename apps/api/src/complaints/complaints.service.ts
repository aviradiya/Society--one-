import { BadRequestException, ForbiddenException, HttpException, HttpStatus, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { PoolClient } from 'pg';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  TenantContext, isManagement, oneOf, optionalUuid, pagination, requiredText, assertUuid, requireRole,
} from '../common/tenant-request';

/** At most this many anonymous complaints per person in 30 days (stops spam and harassment). */
export const ANONYMOUS_MONTHLY_LIMIT = 3;

export const COMPLAINT_STATUSES = ['open', 'assigned', 'in_progress', 'resolved', 'closed', 'reopened'] as const;
export const COMPLAINT_PRIORITIES = ['low', 'normal', 'high', 'urgent'] as const;
export type ComplaintStatus = typeof COMPLAINT_STATUSES[number];

const COMPLAINT_COLUMNS = `c.id AS "complaintId", c.title, c.description, c.category, c.status, c.priority,
  c.unit_id AS "unitId", un.unit_number AS "unitNumber", c.created_by AS "createdBy", cu.display_name AS "createdByName",
  c.assigned_to AS "assignedTo", au.display_name AS "assignedToName", c.due_at AS "dueAt",
  c.resolved_at AS "resolvedAt", c.created_at AS "createdAt", c.updated_at AS "updatedAt",
  c.is_anonymous AS "isAnonymous"`;

export const ANONYMOUS_LABEL = 'Anonymous member';

type ComplaintRow = Record<string, unknown> & { createdBy?: unknown; isAnonymous?: unknown };

/**
 * Anonymous complaints: only the person who raised it sees who raised it.
 * Everyone else (including the society office) gets no name, user id or flat.
 */
export function maskComplaint<T extends ComplaintRow>(row: T, viewerId: string): T {
  if (row.isAnonymous !== true || row.createdBy === viewerId) return { ...row, mine: row.createdBy === viewerId };
  return { ...row, createdBy: null, createdByName: ANONYMOUS_LABEL, unitId: null, unitNumber: null, mine: false };
}

/** Comments written by the anonymous complainant show as "Anonymous member" to everyone else. */
export function maskComment<T extends Record<string, unknown>>(comment: T, complaint: ComplaintRow, viewerId: string): T {
  const hide = complaint.isAnonymous === true && complaint.createdBy !== viewerId && comment.authorId === complaint.createdBy;
  return hide ? { ...comment, authorId: null, authorName: ANONYMOUS_LABEL } : comment;
}

const COMPLAINT_FROM = `FROM complaints c
  LEFT JOIN units un ON un.id = c.unit_id AND un.society_id = c.society_id
  LEFT JOIN users cu ON cu.id = c.created_by
  LEFT JOIN users au ON au.id = c.assigned_to`;

/**
 * Who may change a complaint to which status.
 * Management (society admin / committee) can move a complaint anywhere.
 * The person who raised it may only close a resolved complaint or reopen a resolved/closed one.
 */
export function canChangeStatus(ctx: TenantContext, complaint: { status: string; createdBy: string }, next: ComplaintStatus): boolean {
  if (isManagement(ctx)) return complaint.status !== next;
  if (complaint.createdBy !== ctx.membership.userId) return false;
  if (next === 'closed') return complaint.status === 'resolved';
  if (next === 'reopened') return complaint.status === 'resolved' || complaint.status === 'closed';
  return false;
}

@Injectable()
export class ComplaintsService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  async list(ctx: TenantContext, query: { status?: string; page?: string; pageSize?: string }) {
    const { page, pageSize, offset } = pagination(query.page, query.pageSize);
    const status = query.status ? oneOf(query.status, COMPLAINT_STATUSES, 'status') : null;
    const everyone = isManagement(ctx);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT ${COMPLAINT_COLUMNS},
                (SELECT count(*)::int FROM complaint_comments cc WHERE cc.complaint_id = c.id AND cc.society_id = c.society_id) AS "commentCount"
         ${COMPLAINT_FROM}
         WHERE c.society_id = $1
           AND ($2::text IS NULL OR c.status = $2)
           AND ($3::boolean OR c.created_by = $4 OR ($5::uuid IS NOT NULL AND c.unit_id = $5))
         ORDER BY CASE c.priority WHEN 'urgent' THEN 0 WHEN 'high' THEN 1 WHEN 'normal' THEN 2 ELSE 3 END, c.created_at DESC
         LIMIT $6 OFFSET $7`,
        [ctx.societyId, status, everyone, ctx.membership.userId, ctx.membership.unitId, pageSize, offset],
      );
      return { items: result.rows.map((r) => maskComplaint(r, ctx.membership.userId)), page, pageSize };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    const title = requiredText(body.title, 'Title', 180);
    const description = requiredText(body.description, 'Description', 4000);
    const category = requiredText(body.category, 'Category', 80);
    const priority = oneOf(body.priority, COMPLAINT_PRIORITIES, 'priority', 'normal');
    // Residents always file against their own flat; management may file for any flat (or none, for common areas).
    const requestedUnit = optionalUuid(body.unitId, 'unitId');
    if (body.isAnonymous !== undefined && typeof body.isAnonymous !== 'boolean') throw new BadRequestException('isAnonymous must be true or false');
    const isAnonymous = body.isAnonymous === true;
    // An anonymous complaint is not linked to a flat at all, so flat-mates and the office cannot trace it.
    const unitId = isAnonymous ? null : isManagement(ctx) ? requestedUnit : ctx.membership.unitId;
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      if (unitId) await this.assertActiveUnit(client, ctx.societyId, unitId);
      if (isAnonymous) await this.assertAnonymousAllowed(client, ctx);
      const result = await client.query(
        `INSERT INTO complaints (society_id, unit_id, title, description, category, priority, created_by, is_anonymous)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8)
         RETURNING id AS "complaintId", status, priority, created_at AS "createdAt", is_anonymous AS "isAnonymous"`,
        [ctx.societyId, unitId, title, description, category, priority, ctx.membership.userId, isAnonymous],
      );
      const row = result.rows[0];
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'complaint.created', 'complaint', row.complaintId, { priority, anonymous: isAnonymous });
      return row;
    });
  }

  async get(ctx: TenantContext, complaintId: string) {
    assertUuid(complaintId, 'complaintId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const complaint = await this.loadVisible(client, ctx, complaintId);
      const comments = await client.query(
        `SELECT cc.id AS "commentId", cc.body, cc.author_id AS "authorId", u.display_name AS "authorName", cc.created_at AS "createdAt"
         FROM complaint_comments cc LEFT JOIN users u ON u.id = cc.author_id
         WHERE cc.society_id = $1 AND cc.complaint_id = $2
         ORDER BY cc.created_at ASC LIMIT 500`,
        [ctx.societyId, complaintId],
      );
      const viewer = ctx.membership.userId;
      return { ...maskComplaint(complaint, viewer), comments: comments.rows.map((c) => maskComment(c, complaint, viewer)) };
    });
  }

  async addComment(ctx: TenantContext, complaintId: string, body: Record<string, unknown>) {
    assertUuid(complaintId, 'complaintId');
    const text = requiredText(body.body, 'Comment', 2000);
    const { saved, complaint } = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const complaint = await this.loadVisible(client, ctx, complaintId);
      const result = await client.query(
        `INSERT INTO complaint_comments (society_id, complaint_id, author_id, body)
         VALUES ($1,$2,$3,$4)
         RETURNING id AS "commentId", body, created_at AS "createdAt"`,
        [ctx.societyId, complaintId, ctx.membership.userId, text],
      );
      await client.query('UPDATE complaints SET updated_at = now() WHERE society_id = $1 AND id = $2', [ctx.societyId, complaintId]);
      return { saved: result.rows[0], complaint };
    });
    {
      // Office replies go to the person who complained; their replies go to the office.
      const audience = complaint.createdBy === ctx.membership.userId
        ? { kind: 'roles' as const, roles: ['society_admin', 'committee_member'] }
        : { kind: 'users' as const, userIds: [complaint.createdBy] };
      void this.notifications?.notify(ctx.societyId, audience, {
        title: 'New reply on your complaint', body: String(complaint.title ?? ''), data: { type: 'complaint', id: complaintId },
      }, ctx.membership.userId);
    }
    return saved;
  }

  async updateStatus(ctx: TenantContext, complaintId: string, body: Record<string, unknown>) {
    assertUuid(complaintId, 'complaintId');
    const next = oneOf(body.status, COMPLAINT_STATUSES, 'status');
    if (next === 'open') throw new BadRequestException('Use "reopened" to reopen a complaint');
    const assignedTo = optionalUuid(body.assignedTo, 'assignedTo');
    if (assignedTo && !isManagement(ctx)) throw new ForbiddenException('Only the society office can assign complaints');
    let createdBy = '';
    let title = '';
    const updated = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const current = await this.loadVisible(client, ctx, complaintId, true);
      createdBy = current.createdBy;
      title = String(current.title ?? '');
      if (!canChangeStatus(ctx, current, next)) {
        throw new ForbiddenException(`Complaint cannot be moved from ${current.status} to ${next}`);
      }
      if (assignedTo) {
        const member = await client.query(
          `SELECT 1 FROM memberships WHERE society_id = $1 AND user_id = $2 AND status = 'active' LIMIT 1`,
          [ctx.societyId, assignedTo],
        );
        if (!member.rowCount) throw new BadRequestException('Assigned person is not an active member of this society');
      }
      const result = await client.query(
        `UPDATE complaints SET status = $3,
                assigned_to = COALESCE($4, assigned_to),
                resolved_at = CASE WHEN $3 = 'resolved' THEN now() WHEN $3 = 'reopened' THEN NULL ELSE resolved_at END,
                updated_at = now()
         WHERE society_id = $1 AND id = $2
         RETURNING id AS "complaintId", status, assigned_to AS "assignedTo", resolved_at AS "resolvedAt", updated_at AS "updatedAt"`,
        [ctx.societyId, complaintId, next, assignedTo],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'complaint.status_changed', 'complaint', complaintId, {
        from: current.status, to: next, assignedTo,
      });
      return result.rows[0];
    });
    if (createdBy && createdBy !== ctx.membership.userId) {
      const labels: Record<string, string> = { assigned: 'Assigned', in_progress: 'In progress', resolved: 'Resolved', closed: 'Closed', reopened: 'Reopened' };
      void this.notifications?.notify(ctx.societyId, { kind: 'users', userIds: [createdBy] }, {
        title: `Complaint ${(labels[next] ?? next).toLowerCase()}`, body: title, data: { type: 'complaint', id: complaintId },
      });
    }
    return updated;
  }

  // ---------- Anonymous complaint settings ----------

  async getSettings(ctx: TenantContext) {
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const r = await client.query('SELECT allow_anonymous_complaints AS "allowAnonymous" FROM societies WHERE id = $1', [ctx.societyId]);
      return { allowAnonymous: r.rows[0]?.allowAnonymous !== false, anonymousMonthlyLimit: ANONYMOUS_MONTHLY_LIMIT };
    });
  }

  async setSettings(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ['society_admin'], 'Only a Society Admin can change complaint settings');
    if (typeof body.allowAnonymous !== 'boolean') throw new BadRequestException('allowAnonymous must be true or false');
    const allow = body.allowAnonymous;
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      await client.query('UPDATE societies SET allow_anonymous_complaints = $2 WHERE id = $1', [ctx.societyId, allow]);
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'society.anonymous_complaints', 'society', ctx.societyId, { allow });
      return { allowAnonymous: allow, anonymousMonthlyLimit: ANONYMOUS_MONTHLY_LIMIT };
    });
  }

  /** Society must allow anonymous complaints, and the person must be under the monthly limit. */
  private async assertAnonymousAllowed(client: PoolClient, ctx: TenantContext) {
    const setting = await client.query('SELECT allow_anonymous_complaints AS "allow" FROM societies WHERE id = $1', [ctx.societyId]);
    if (setting.rows[0]?.allow === false) {
      throw new ForbiddenException('Your society has turned off anonymous complaints. Please file it with your name.');
    }
    const recent = await client.query(
      `SELECT count(*)::int AS n FROM complaints
       WHERE society_id = $1 AND created_by = $2 AND is_anonymous AND created_at > now() - interval '30 days'`,
      [ctx.societyId, ctx.membership.userId],
    );
    if ((recent.rows[0]?.n ?? 0) >= ANONYMOUS_MONTHLY_LIMIT) {
      throw new HttpException(
        `You can file at most ${ANONYMOUS_MONTHLY_LIMIT} anonymous complaints in 30 days. Please file this one with your name.`,
        HttpStatus.TOO_MANY_REQUESTS,
      );
    }
  }

  private async assertActiveUnit(client: PoolClient, societyId: string, unitId: string) {
    const unit = await client.query(`SELECT 1 FROM units WHERE society_id = $1 AND id = $2 AND status = 'active'`, [societyId, unitId]);
    if (!unit.rowCount) throw new BadRequestException('Flat is not active in this society');
  }

  /** Loads a complaint only if the caller may see it; otherwise reports "not found" to avoid leaking existence. */
  private async loadVisible(client: PoolClient, ctx: TenantContext, complaintId: string, lock = false) {
    const result = await client.query(
      `SELECT ${COMPLAINT_COLUMNS} ${COMPLAINT_FROM}
       WHERE c.society_id = $1 AND c.id = $2 ${lock ? 'FOR UPDATE OF c' : ''}`,
      [ctx.societyId, complaintId],
    );
    const row = result.rows[0];
    if (!row) throw new NotFoundException('Complaint not found');
    const visible = isManagement(ctx) || row.createdBy === ctx.membership.userId
      || (ctx.membership.unitId !== null && row.unitId === ctx.membership.unitId);
    if (!visible) throw new NotFoundException('Complaint not found');
    return row as { complaintId: string; status: string; createdBy: string; unitId: string | null; isAnonymous?: boolean } & Record<string, unknown>;
  }
}

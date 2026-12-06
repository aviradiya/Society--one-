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
/** One complaint about the same flat per person per week. */
export const SAME_FLAT_DAYS = 7;
/** Two complaints marked false/abusive by the Society Admin pause anonymous complaints for 90 days. */
export const FLAGS_BEFORE_BLOCK = 2;
export const BLOCK_DAYS = 90;

/** A short subject from the first line of the message, for lists and notifications. */
export function titleFrom(message: string) {
  const firstLine = message.trim().split(/\r?\n/)[0].replace(/\s+/g, ' ').trim();
  return firstLine.length <= 80 ? firstLine : `${firstLine.slice(0, 77).trimEnd()}…`;
}

/** "Complaint about a neighbour" reasons and the polite message the flat receives from the office. */
export const NEIGHBOUR_REASONS: Record<string, { label: string; notice: string }> = {
  noise: { label: 'Noise / jumping', notice: 'There has been a complaint about noise or jumping from your flat. Please take care, especially early morning and late at night.' },
  water: { label: 'Water spilling or dripping', notice: 'There has been a complaint about water spilling or dripping from your flat. Please check your balcony, plants and pipes.' },
  volume: { label: 'Loud TV / music', notice: 'There has been a complaint about loud TV or music from your flat. Please keep the volume low.' },
  parking: { label: 'Wrong parking', notice: 'There has been a complaint about how a vehicle from your flat is parked. Please park only in your allotted space.' },
  garbage: { label: 'Garbage', notice: 'There has been a complaint about garbage near your flat. Please use the dustbins and collection timings.' },
  pets: { label: 'Pets', notice: 'There has been a complaint about a pet from your flat. Please keep common areas clean and quiet.' },
  smoking: { label: 'Smoking', notice: 'There has been a complaint about smoking in a common area near your flat. Please avoid smoking there.' },
  other: { label: 'Other', notice: 'The society office has received a complaint about your flat. Please contact the office if you have questions.' },
};

/**
 * Words that stop an anonymous complaint (English, Hindi and Gujarati, in Latin and native script).
 * This catches obvious abuse only; the Society Admin still reviews every anonymous complaint.
 */
const ABUSIVE_LATIN = [
  'fuck', 'fucking', 'shit', 'bitch', 'bastard', 'asshole', 'motherfucker',
  'chutiya', 'chutia', 'madarchod', 'bhenchod', 'behenchod', 'bhosdike', 'bhosdi', 'gandu', 'harami', 'haramkhor',
  'randi', 'kamina', 'kamine', 'lavda', 'lauda', 'loda', 'lodu', 'gaand', 'bhadva', 'bhadwa',
];
const ABUSIVE_NATIVE = ['चूतिया', 'मादरचोद', 'बहनचोद', 'भोसड', 'गांडू', 'हरामी', 'रंडी', 'कमीना', 'भड़वा', 'ભોસ', 'ગાંડુ', 'હરામી', 'લવડ', 'ભડવ', 'રાંડ'];

export function containsAbuse(text: string): boolean {
  const lower = text.toLowerCase();
  const words = lower.split(/[^a-z]+/).filter(Boolean);
  if (words.some((w) => ABUSIVE_LATIN.includes(w))) return true;
  return ABUSIVE_NATIVE.some((w) => text.includes(w));
}

export const COMPLAINT_STATUSES = ['open', 'assigned', 'in_progress', 'resolved', 'closed', 'reopened'] as const;
export const COMPLAINT_PRIORITIES = ['low', 'normal', 'high', 'urgent'] as const;
export type ComplaintStatus = typeof COMPLAINT_STATUSES[number];

const COMPLAINT_COLUMNS = `c.id AS "complaintId", c.title, c.description, c.category, c.status, c.priority,
  c.unit_id AS "unitId", un.unit_number AS "unitNumber", c.created_by AS "createdBy", cu.display_name AS "createdByName",
  c.assigned_to AS "assignedTo", au.display_name AS "assignedToName", c.due_at AS "dueAt",
  c.resolved_at AS "resolvedAt", c.created_at AS "createdAt", c.updated_at AS "updatedAt",
  c.is_anonymous AS "isAnonymous", c.target_unit_id AS "targetUnitId", tu.unit_number AS "targetUnitNumber",
  c.review_status AS "reviewStatus", c.review_note AS "reviewNote", c.reviewed_at AS "reviewedAt"`;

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
  LEFT JOIN users au ON au.id = c.assigned_to
  LEFT JOIN units tu ON tu.id = c.target_unit_id AND tu.society_id = c.society_id`;

type Viewer = 'admin' | 'committee' | 'resident';
const viewerOf = (ctx: TenantContext): Viewer =>
  ctx.membership.role === 'society_admin' ? 'admin' : ctx.membership.role === 'committee_member' ? 'committee' : 'resident';

/**
 * Who may change a complaint to which status.
 * Management (society admin / committee) can move a complaint anywhere.
 * The person who raised it may only close a resolved complaint or reopen a resolved/closed one.
 */
export function canChangeStatus(ctx: TenantContext, complaint: { status: string; createdBy: string; reviewStatus?: unknown }, next: ComplaintStatus): boolean {
  if (complaint.reviewStatus === 'pending_review' || complaint.reviewStatus === 'rejected' || complaint.reviewStatus === 'flagged') return false;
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

  async list(ctx: TenantContext, query: { status?: string; review?: string; page?: string; pageSize?: string }) {
    const { page, pageSize, offset } = pagination(query.page, query.pageSize);
    const status = query.status ? oneOf(query.status, COMPLAINT_STATUSES, 'status') : null;
    const pendingOnly = query.review === 'pending';
    const viewer = viewerOf(ctx);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const otherAdmins = viewer === 'admin' ? await this.otherAdminsExist(client, ctx) : false;
      const result = await client.query(
        `SELECT ${COMPLAINT_COLUMNS},
                (SELECT count(*)::int FROM complaint_comments cc WHERE cc.complaint_id = c.id AND cc.society_id = c.society_id) AS "commentCount"
         ${COMPLAINT_FROM}
         WHERE c.society_id = $1
           AND ($2::text IS NULL OR c.status = $2)
           AND (NOT $8::boolean OR c.review_status = 'pending_review')
           AND (
             -- Society Admin: everything, except an unreviewed anonymous complaint about their own flat when another admin can review it.
             ($3 = 'admin' AND NOT (c.is_anonymous AND COALESCE(c.review_status, '') <> 'approved'
                                    AND $5::uuid IS NOT NULL AND c.target_unit_id = $5 AND $6::boolean))
             -- Committee: named complaints, and anonymous ones only after the Society Admin approved them.
             OR ($3 = 'committee' AND (NOT c.is_anonymous OR c.review_status = 'approved' OR c.created_by = $4))
             -- Residents: their own, and named complaints of their flat.
             OR ($3 = 'resident' AND (c.created_by = $4 OR ($5::uuid IS NOT NULL AND c.unit_id = $5 AND NOT c.is_anonymous)))
           )
         ORDER BY (c.review_status = 'pending_review') DESC NULLS LAST,
                  -- Open work first; resolved/closed ones go below, however urgent they once were.
                  (c.status IN ('resolved','closed')) ASC,
                  CASE c.priority WHEN 'urgent' THEN 0 WHEN 'high' THEN 1 WHEN 'normal' THEN 2 ELSE 3 END, c.created_at DESC
         LIMIT $7 OFFSET $9`,
        [ctx.societyId, status, viewer, ctx.membership.userId, ctx.membership.unitId, otherAdmins, pageSize, pendingOnly, offset],
      );
      return { items: result.rows.map((r) => maskComplaint(r, ctx.membership.userId)), page, pageSize };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    // People write one WhatsApp-style message; the subject is made from its start when not given.
    const description = requiredText(body.description, 'What is the problem', 4000);
    const title = typeof body.title === 'string' && body.title.trim() ? requiredText(body.title, 'Title', 180) : titleFrom(description);
    const category = requiredText(body.category, 'Category', 80);
    const priority = oneOf(body.priority, COMPLAINT_PRIORITIES, 'priority', 'normal');
    // Residents always file against their own flat; management may file for any flat (or none, for common areas).
    const requestedUnit = optionalUuid(body.unitId, 'unitId');
    if (body.isAnonymous !== undefined && typeof body.isAnonymous !== 'boolean') throw new BadRequestException('isAnonymous must be true or false');
    // "Complaint about a neighbour": the flat it is about. Always anonymous.
    const aboutUnitId = optionalUuid(body.aboutUnitId, 'aboutUnitId');
    if (aboutUnitId && aboutUnitId === ctx.membership.unitId) throw new BadRequestException('You cannot file a complaint about your own flat');
    const isAnonymous = body.isAnonymous === true || aboutUnitId !== null;
    // An anonymous complaint is not linked to the complainant's flat at all, so nobody can trace it from there.
    const unitId = isAnonymous ? null : isManagement(ctx) ? requestedUnit : ctx.membership.unitId;
    if (isAnonymous && containsAbuse(`${title} ${description}`)) {
      throw new BadRequestException('Please remove abusive words. You can describe the problem politely, or file it with your name.');
    }
    const row = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      if (unitId) await this.assertActiveUnit(client, ctx.societyId, unitId);
      if (aboutUnitId) await this.assertActiveUnit(client, ctx.societyId, aboutUnitId);
      if (isAnonymous) await this.assertAnonymousAllowed(client, ctx, aboutUnitId);
      const result = await client.query(
        `INSERT INTO complaints (society_id, unit_id, title, description, category, priority, created_by, is_anonymous, target_unit_id, review_status)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10)
         RETURNING id AS "complaintId", status, priority, created_at AS "createdAt", is_anonymous AS "isAnonymous", review_status AS "reviewStatus"`,
        [ctx.societyId, unitId, title, description, category, priority, ctx.membership.userId, isAnonymous, aboutUnitId,
          isAnonymous ? 'pending_review' : null],
      );
      const created = result.rows[0];
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'complaint.created', 'complaint', created.complaintId, { priority, anonymous: isAnonymous });
      return created;
    });
    if (isAnonymous) {
      // The message never says who complained or which flat it is about.
      void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['society_admin'] }, {
        title: 'Anonymous complaint to review', body: 'Open Complaints to approve or reject it.', data: { type: 'complaint', id: row.complaintId },
      }, ctx.membership.userId);
    } else {
      // A normal complaint goes straight to the society office.
      const prefix = priority === 'urgent' ? '🚨 ' : '';
      void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['society_admin', 'committee_member'] }, {
        title: `${prefix}New complaint`, body: title, data: { type: 'complaint', id: row.complaintId },
      }, ctx.membership.userId);
    }
    return row;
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
      let aboutFlat: Record<string, unknown> | undefined;
      if (complaint.targetUnitId && isManagement(ctx)) {
        const residents = await client.query(
          `SELECT u.display_name AS name FROM memberships m JOIN users u ON u.id = m.user_id
           WHERE m.society_id = $1 AND m.unit_id = $2 AND m.status = 'active' ORDER BY u.display_name NULLS LAST LIMIT 10`,
          [ctx.societyId, complaint.targetUnitId],
        );
        const recent = await client.query(
          `SELECT count(DISTINCT created_by)::int AS people, count(*)::int AS complaints FROM complaints
           WHERE society_id = $1 AND target_unit_id = $2 AND created_at > now() - interval '30 days'`,
          [ctx.societyId, complaint.targetUnitId],
        );
        aboutFlat = {
          residents: residents.rows.map((r: { name: string | null }) => r.name).filter(Boolean),
          peopleComplained30d: recent.rows[0]?.people ?? 0,
          complaints30d: recent.rows[0]?.complaints ?? 0,
        };
      }
      return {
        ...maskComplaint(complaint, viewer),
        ...(aboutFlat ? { aboutFlat } : {}),
        comments: comments.rows.map((c) => maskComment(c, complaint, viewer)),
      };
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
    if (next === 'reopened' && !isManagement(ctx)) {
      // The resident is not satisfied: the office must look again.
      void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['society_admin', 'committee_member'] }, {
        title: 'Complaint reopened', body: title, data: { type: 'complaint', id: complaintId },
      }, ctx.membership.userId);
    }
    if (createdBy && createdBy !== ctx.membership.userId) {
      const labels: Record<string, string> = { assigned: 'Assigned', in_progress: 'In progress', resolved: 'Resolved', closed: 'Closed', reopened: 'Reopened' };
      void this.notifications?.notify(ctx.societyId, { kind: 'users', userIds: [createdBy] }, {
        title: `Complaint ${(labels[next] ?? next).toLowerCase()}`, body: title, data: { type: 'complaint', id: complaintId },
      });
    }
    return updated;
  }

  // ---------- Society Admin review of anonymous complaints ----------

  async review(ctx: TenantContext, complaintId: string, body: Record<string, unknown>) {
    assertUuid(complaintId, 'complaintId');
    requireRole(ctx, ['society_admin'], 'Only the Society Admin (president) reviews anonymous complaints');
    const decision = oneOf(body.decision, ['approve', 'reject', 'flag'] as const, 'decision');
    const note = typeof body.note === 'string' && body.note.trim() ? body.note.trim().slice(0, 300) : null;
    let createdBy = '';
    let targetUnitId = null as string | null;
    const result = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const current = await this.loadVisible(client, ctx, complaintId, true);
      if (current.reviewStatus !== 'pending_review') throw new BadRequestException('This complaint has already been reviewed');
      createdBy = current.createdBy;
      targetUnitId = (current.targetUnitId as string | null) ?? null;
      // Nobody may punish a complainant for a complaint about their own flat.
      if (decision === 'flag' && targetUnitId && targetUnitId === ctx.membership.unitId) {
        throw new ForbiddenException('This complaint is about your own flat, so you cannot mark it as false. Approve or reject it.');
      }
      const reviewStatus = decision === 'approve' ? 'approved' : decision === 'reject' ? 'rejected' : 'flagged';
      await client.query(
        `UPDATE complaints SET review_status = $3, reviewed_by = $4, reviewed_at = now(), review_note = $5,
                status = CASE WHEN $3 = 'approved' THEN status ELSE 'closed' END, updated_at = now()
         WHERE society_id = $1 AND id = $2`,
        [ctx.societyId, complaintId, reviewStatus, ctx.membership.userId, note],
      );
      let noticeSent = false;
      if (decision === 'approve' && targetUnitId) {
        const reason = Object.values(NEIGHBOUR_REASONS).find((r) => r.label === current.category) ?? NEIGHBOUR_REASONS.other;
        await client.query(
          `INSERT INTO unit_notices (society_id, unit_id, complaint_id, category, message, sent_by) VALUES ($1,$2,$3,$4,$5,$6)`,
          [ctx.societyId, targetUnitId, complaintId, String(current.category), reason.notice, ctx.membership.userId],
        );
        noticeSent = true;
      }
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'complaint.reviewed', 'complaint', complaintId, { decision, noticeSent });
      return { complaintId, reviewStatus, noticeSent };
    });
    const tellComplainant: Record<string, string> = {
      approve: targetUnitId ? 'Accepted. The flat has been asked politely by the society office.' : 'Accepted by the society office.',
      reject: note ? `Not accepted: ${note}` : 'Not accepted by the society office.',
      flag: note ? `Not accepted: ${note}` : 'Not accepted by the society office.',
    };
    void this.notifications?.notify(ctx.societyId, { kind: 'users', userIds: [createdBy] }, {
      title: 'Your anonymous complaint', body: tellComplainant[decision], data: { type: 'complaint', id: complaintId },
    });
    if (result.noticeSent && targetUnitId) {
      void this.notifications?.notify(ctx.societyId, { kind: 'unit', unitId: targetUnitId }, {
        title: 'Message from the society office', body: 'Please open Notices in the app.', data: { type: 'notice' },
      }, ctx.membership.userId);
    }
    return result;
  }

  /** Messages from the office to the caller's own flat (never says who complained). */
  async myFlatNotices(ctx: TenantContext) {
    if (!ctx.membership.unitId) return { items: [] };
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const r = await client.query(
        `SELECT id AS "noticeId", category, message, created_at AS "createdAt" FROM unit_notices
         WHERE society_id = $1 AND unit_id = $2 AND created_at > now() - interval '90 days'
         ORDER BY created_at DESC LIMIT 20`,
        [ctx.societyId, ctx.membership.unitId],
      );
      return { items: r.rows };
    });
  }

  private async otherAdminsExist(client: PoolClient, ctx: TenantContext): Promise<boolean> {
    const r = await client.query(
      `SELECT count(*)::int AS n FROM memberships m JOIN roles ro ON ro.id = m.role_id
       WHERE m.society_id = $1 AND m.status = 'active' AND ro.code = 'society_admin' AND m.user_id <> $2`,
      [ctx.societyId, ctx.membership.userId],
    );
    return (r.rows[0]?.n ?? 0) > 0;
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
  private async assertAnonymousAllowed(client: PoolClient, ctx: TenantContext, aboutUnitId: string | null = null) {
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
    const flags = await client.query(
      `SELECT count(*)::int AS n FROM complaints
       WHERE society_id = $1 AND created_by = $2 AND review_status = 'flagged' AND reviewed_at > now() - ($3::int * interval '1 day')`,
      [ctx.societyId, ctx.membership.userId, BLOCK_DAYS],
    );
    if ((flags.rows[0]?.n ?? 0) >= FLAGS_BEFORE_BLOCK) {
      throw new ForbiddenException(`Anonymous complaints are paused for your account for ${BLOCK_DAYS} days because earlier ones were marked false. You can still file with your name.`);
    }
    if (aboutUnitId) {
      const same = await client.query(
        `SELECT 1 FROM complaints WHERE society_id = $1 AND created_by = $2 AND target_unit_id = $3
           AND created_at > now() - ($4::int * interval '1 day') LIMIT 1`,
        [ctx.societyId, ctx.membership.userId, aboutUnitId, SAME_FLAT_DAYS],
      );
      if (same.rowCount) {
        throw new HttpException(`You already complained about this flat in the last ${SAME_FLAT_DAYS} days. The office is looking at it.`, HttpStatus.TOO_MANY_REQUESTS);
      }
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
    const me = ctx.membership.userId;
    const viewer = viewerOf(ctx);
    const unreviewedAnonymous = row.isAnonymous === true && row.reviewStatus !== 'approved';
    let visible: boolean;
    if (row.createdBy === me) visible = true;
    else if (viewer === 'admin') {
      visible = !(unreviewedAnonymous && row.targetUnitId && row.targetUnitId === ctx.membership.unitId && await this.otherAdminsExist(client, ctx));
    } else if (viewer === 'committee') visible = !unreviewedAnonymous;
    else visible = ctx.membership.unitId !== null && row.unitId === ctx.membership.unitId && row.isAnonymous !== true;
    if (!visible) throw new NotFoundException('Complaint not found');
    return row as {
      complaintId: string; status: string; createdBy: string; unitId: string | null; isAnonymous?: boolean;
      targetUnitId?: string | null; reviewStatus?: string | null; category?: string;
    } & Record<string, unknown>;
  }
}

import { BadRequestException, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  MANAGEMENT_ROLES, TenantContext, assertUuid, isManagement, oneOf, optionalTimestamp, pagination, requireRole, requiredText,
} from '../common/tenant-request';

export const NOTICE_PRIORITIES = ['normal', 'important', 'emergency'] as const;

const NOTICE_COLUMNS = `n.id AS "noticeId", n.title, n.body, n.priority, n.published_at AS "publishedAt",
  n.expires_at AS "expiresAt", n.created_by AS "createdBy", u.display_name AS "createdByName", n.created_at AS "createdAt"`;

@Injectable()
export class NoticesService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  private announce(ctx: TenantContext, notice: { noticeId: string; title: string; priority: string }) {
    const prefix = notice.priority === 'emergency' ? '🚨 ' : notice.priority === 'important' ? '📢 ' : '';
    void this.notifications?.notify(ctx.societyId, { kind: 'society' }, {
      title: `${prefix}New notice`, body: notice.title, data: { type: 'notice', id: notice.noticeId },
    }, ctx.membership.userId);
  }

  /** Members see live notices; the society office also sees drafts and expired notices. */
  async list(ctx: TenantContext, query: { page?: string; pageSize?: string; includeAll?: string }) {
    const { page, pageSize, offset } = pagination(query.page, query.pageSize);
    const showAll = isManagement(ctx) && query.includeAll === 'true';
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT ${NOTICE_COLUMNS}
         FROM notices n LEFT JOIN users u ON u.id = n.created_by
         WHERE n.society_id = $1
           AND ($2::boolean OR (n.published_at IS NOT NULL AND n.published_at <= now()
                                AND (n.expires_at IS NULL OR n.expires_at > now())))
         -- Emergency/important notices stay on top for a week, then take their place by date.
         ORDER BY CASE WHEN COALESCE(n.published_at, n.created_at) < now() - interval '7 days' THEN 2
                       WHEN n.priority = 'emergency' THEN 0 WHEN n.priority = 'important' THEN 1 ELSE 2 END,
                  COALESCE(n.published_at, n.created_at) DESC
         LIMIT $3 OFFSET $4`,
        [ctx.societyId, showAll, pageSize, offset],
      );
      return { items: result.rows, page, pageSize };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can post notices');
    const title = requiredText(body.title, 'Title', 180);
    const text = requiredText(body.body, 'Notice text', 8000);
    const priority = oneOf(body.priority, NOTICE_PRIORITIES, 'priority', 'normal');
    const publishNow = body.publish !== false;
    const expiresAt = optionalTimestamp(body.expiresAt, 'expiresAt');
    if (expiresAt && expiresAt.getTime() <= Date.now()) throw new BadRequestException('Expiry must be in the future');
    const created = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO notices (society_id, title, body, priority, published_at, expires_at, created_by)
         VALUES ($1,$2,$3,$4, CASE WHEN $5::boolean THEN now() ELSE NULL END, $6, $7)
         RETURNING id AS "noticeId", title, priority, published_at AS "publishedAt", expires_at AS "expiresAt"`,
        [ctx.societyId, title, text, priority, publishNow, expiresAt, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'notice.created', 'notice', result.rows[0].noticeId, { priority, publishNow });
      return result.rows[0];
    });
    if (publishNow) this.announce(ctx, created);
    return created;
  }

  async publish(ctx: TenantContext, noticeId: string) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can publish notices');
    assertUuid(noticeId, 'noticeId');
    const published = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const previous = await client.query(`SELECT published_at FROM notices WHERE society_id = $1 AND id = $2 FOR UPDATE`, [ctx.societyId, noticeId]);
      const result = await client.query(
        `UPDATE notices SET published_at = COALESCE(published_at, now())
         WHERE society_id = $1 AND id = $2
         RETURNING id AS "noticeId", title, priority, published_at AS "publishedAt"`,
        [ctx.societyId, noticeId],
      );
      if (!result.rowCount) throw new NotFoundException('Notice not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'notice.published', 'notice', noticeId);
      return { ...result.rows[0], wasDraft: previous.rows[0]?.published_at == null };
    });
    if (published.wasDraft) this.announce(ctx, published);
    const { wasDraft: _ignored, ...response } = published;
    return response;
  }

  /** Notices are never deleted; withdrawing one expires it immediately so the history stays auditable. */
  async withdraw(ctx: TenantContext, noticeId: string) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can withdraw notices');
    assertUuid(noticeId, 'noticeId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE notices SET expires_at = now()
         WHERE society_id = $1 AND id = $2 AND (expires_at IS NULL OR expires_at > now())
         RETURNING id AS "noticeId", expires_at AS "expiresAt"`,
        [ctx.societyId, noticeId],
      );
      if (!result.rowCount) throw new NotFoundException('Notice not found or already expired');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'notice.withdrawn', 'notice', noticeId);
      return result.rows[0];
    });
  }
}

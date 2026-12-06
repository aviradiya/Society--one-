import { BadRequestException, Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid, isManagement, isoDate, optionalText, requireRole, requiredText } from '../common/tenant-request';

const MANAGEMENT = ['society_admin', 'committee_member'] as const;

const COLUMNS = `r.id AS "reminderId", r.title, r.notes, r.interval_days AS "intervalDays",
  r.next_due AS "nextDue", r.last_done AS "lastDone", r.is_active AS "isActive",
  (r.next_due - current_date) AS "daysLeft"`;

function intervalDays(value: unknown): number {
  const n = Number(value);
  if (!Number.isInteger(n) || n < 1 || n > 3660) throw new BadRequestException('Repeat every must be 1–3660 days');
  return n;
}

@Injectable()
export class RemindersService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  /** Office only. Overdue first, then by due date. */
  async list(ctx: TenantContext) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can see maintenance reminders');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT ${COLUMNS} FROM maintenance_reminders r
         WHERE r.society_id = $1 AND r.is_active ORDER BY r.next_due, r.title`,
        [ctx.societyId],
      );
      return { items: result.rows };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can add reminders');
    const title = requiredText(body.title, 'Title', 120);
    const notes = optionalText(body.notes, 'Notes', 300);
    const every = intervalDays(body.intervalDays);
    const nextDue = isoDate(body.nextDue, 'nextDue');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO maintenance_reminders (society_id, title, notes, interval_days, next_due, created_by)
         VALUES ($1,$2,$3,$4,$5,$6)
         RETURNING id AS "reminderId", title, notes, interval_days AS "intervalDays",
                   next_due AS "nextDue", last_done AS "lastDone", is_active AS "isActive",
                   (next_due - current_date) AS "daysLeft"`,
        [ctx.societyId, title, notes, every, nextDue, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'reminder.created', 'reminder', result.rows[0].reminderId, { title, every });
      return result.rows[0];
    });
  }

  /** Mark it done today; the next due date rolls forward by the interval. */
  async markDone(ctx: TenantContext, reminderId: string) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can update reminders');
    assertUuid(reminderId, 'reminderId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE maintenance_reminders
         SET last_done = current_date, next_due = current_date + interval_days
         WHERE society_id = $1 AND id = $2 AND is_active
         RETURNING id AS "reminderId", next_due AS "nextDue", last_done AS "lastDone"`,
        [ctx.societyId, reminderId],
      );
      if (!result.rowCount) throw new NotFoundException('Reminder not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'reminder.done', 'reminder', reminderId);
      return result.rows[0];
    });
  }

  async update(ctx: TenantContext, reminderId: string, body: Record<string, unknown>) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can update reminders');
    assertUuid(reminderId, 'reminderId');
    const title = body.title !== undefined ? requiredText(body.title, 'Title', 120) : null;
    const notes = body.notes !== undefined ? optionalText(body.notes, 'Notes', 300) : null;
    const every = body.intervalDays !== undefined ? intervalDays(body.intervalDays) : null;
    const nextDue = body.nextDue !== undefined ? isoDate(body.nextDue, 'nextDue') : null;
    const isActive = body.isActive !== undefined ? Boolean(body.isActive) : null;
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE maintenance_reminders SET
           title = COALESCE($3, title), notes = COALESCE($4, notes),
           interval_days = COALESCE($5, interval_days), next_due = COALESCE($6, next_due),
           is_active = COALESCE($7, is_active)
         WHERE society_id = $1 AND id = $2
         RETURNING id AS "reminderId"`,
        [ctx.societyId, reminderId, title, notes, every, nextDue, isActive],
      );
      if (!result.rowCount) throw new NotFoundException('Reminder not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'reminder.updated', 'reminder', reminderId, {});
      return result.rows[0];
    });
  }
}

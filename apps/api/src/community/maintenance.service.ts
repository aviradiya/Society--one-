import { BadRequestException, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid, isoDate, optionalText, requireRole, requiredText } from '../common/tenant-request';

const ADMIN_ONLY = ['society_admin'] as const;
const MANAGEMENT = ['society_admin', 'committee_member'] as const;

@Injectable()
export class MaintenanceService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  /** Active reminders, soonest due first, with how many days until (negative = overdue). */
  async list(ctx: TenantContext) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can see maintenance reminders');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT id AS "reminderId", title, notes, interval_days AS "intervalDays",
                next_due AS "nextDue", last_done_at AS "lastDoneAt",
                (next_due - current_date) AS "daysUntil"
         FROM maintenance_reminders
         WHERE society_id = $1 AND is_active = true
         ORDER BY next_due
         LIMIT 200`,
        [ctx.societyId],
      );
      return { items: result.rows };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can add reminders');
    const title = requiredText(body.title, 'Title', 120);
    const notes = optionalText(body.notes, 'Notes', 300);
    const nextDue = isoDate(body.nextDue, 'nextDue');
    const intervalDays = this.readInterval(body.intervalDays);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO maintenance_reminders (society_id, title, notes, interval_days, next_due, created_by)
         VALUES ($1,$2,$3,$4,$5,$6)
         RETURNING id AS "reminderId", title, notes, interval_days AS "intervalDays", next_due AS "nextDue"`,
        [ctx.societyId, title, notes, intervalDays, nextDue, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'reminder.created', 'maintenance_reminder', result.rows[0].reminderId, { title, intervalDays });
      return result.rows[0];
    });
  }

  /**
   * Mark the job done. A repeating reminder rolls to its next date (today + interval);
   * a one-time reminder is switched off.
   */
  async markDone(ctx: TenantContext, reminderId: string) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can update reminders');
    assertUuid(reminderId, 'reminderId');
    const done = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const found = await client.query(
        `SELECT title, interval_days AS "intervalDays" FROM maintenance_reminders
         WHERE society_id = $1 AND id = $2 AND is_active = true FOR UPDATE`,
        [ctx.societyId, reminderId],
      );
      const reminder = found.rows[0] as { title: string; intervalDays: number | null } | undefined;
      if (!reminder) throw new NotFoundException('Reminder not found');
      const result = await client.query(
        `UPDATE maintenance_reminders
         SET last_done_at = current_date,
             next_due = CASE WHEN interval_days IS NULL THEN next_due ELSE current_date + interval_days END,
             is_active = (interval_days IS NOT NULL)
         WHERE society_id = $1 AND id = $2
         RETURNING id AS "reminderId", next_due AS "nextDue", is_active AS "isActive"`,
        [ctx.societyId, reminderId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'reminder.done', 'maintenance_reminder', reminderId, {});
      return { ...result.rows[0], title: reminder.title, repeats: reminder.intervalDays !== null };
    });
    // Tell the office it is done (and when it is next due).
    void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['society_admin', 'committee_member'] }, {
      title: 'Maintenance done ✅',
      body: done.repeats ? `${done.title} — next due ${done.nextDue}` : `${done.title} — done`,
      data: { type: 'reminder' },
    }, ctx.membership.userId);
    return done;
  }

  async remove(ctx: TenantContext, reminderId: string) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can remove reminders');
    assertUuid(reminderId, 'reminderId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE maintenance_reminders SET is_active = false WHERE society_id = $1 AND id = $2 AND is_active = true
         RETURNING id AS "reminderId"`,
        [ctx.societyId, reminderId],
      );
      if (!result.rowCount) throw new NotFoundException('Reminder not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'reminder.removed', 'maintenance_reminder', reminderId);
      return { removed: true };
    });
  }

  private readInterval(value: unknown): number | null {
    if (value === undefined || value === null || value === '') return null;
    const n = Number(value);
    if (!Number.isInteger(n) || n < 1 || n > 3650) throw new BadRequestException('Repeat days must be between 1 and 3650');
    return n;
  }
}

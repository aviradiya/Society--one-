import { BadRequestException, ConflictException, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid, isoDate, requireRole, requiredText } from '../common/tenant-request';

const MANAGEMENT = ['society_admin', 'committee_member'] as const;

@Injectable()
export class PollsService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  /** Open polls first, then closed; each with its options, vote counts, and whether this flat has voted. */
  async list(ctx: TenantContext) {
    const unitId = ctx.membership.unitId;
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const polls = await client.query(
        `SELECT p.id AS "pollId", p.question, p.is_closed AS "isClosed", p.closes_at AS "closesAt", p.created_at AS "createdAt",
                EXISTS (SELECT 1 FROM poll_votes v WHERE v.society_id = p.society_id AND v.poll_id = p.id AND v.unit_id = $2) AS "voted"
         FROM polls p WHERE p.society_id = $1 ORDER BY p.is_closed, p.created_at DESC LIMIT 200`,
        [ctx.societyId, unitId],
      );
      if (!polls.rowCount) return { items: [] };
      const ids = polls.rows.map((p) => p.pollId);
      const options = await client.query(
        `SELECT o.id AS "optionId", o.poll_id AS "pollId", o.label, o.position,
                (SELECT count(*) FROM poll_votes v WHERE v.society_id = o.society_id AND v.option_id = o.id)::int AS "votes",
                EXISTS (SELECT 1 FROM poll_votes v WHERE v.society_id = o.society_id AND v.option_id = o.id AND v.unit_id = $2) AS "mine"
         FROM poll_options o WHERE o.society_id = $1 AND o.poll_id = ANY($3::uuid[]) ORDER BY o.position, o.label`,
        [ctx.societyId, unitId, ids],
      );
      const byPoll = new Map<string, any[]>();
      for (const o of options.rows) (byPoll.get(o.pollId) ?? byPoll.set(o.pollId, []).get(o.pollId))!.push(o);
      return {
        items: polls.rows.map((p) => {
          const opts = byPoll.get(p.pollId) ?? [];
          return { ...p, totalVotes: opts.reduce((s, o) => s + o.votes, 0), options: opts };
        }),
      };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can create a poll');
    const question = requiredText(body.question, 'Question', 200);
    const closesAt = body.closesAt !== undefined && body.closesAt !== null ? isoDate(body.closesAt, 'closesAt') : null;
    const rawOptions = Array.isArray(body.options) ? body.options : [];
    const labels = rawOptions.map((o) => String(o ?? '').trim()).filter((o) => o.length > 0).slice(0, 10);
    if (labels.length < 2) throw new BadRequestException('Add at least two options');

    const poll = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const created = await client.query(
        `INSERT INTO polls (society_id, question, closes_at, created_by) VALUES ($1,$2,$3,$4)
         RETURNING id AS "pollId", question`,
        [ctx.societyId, question, closesAt, ctx.membership.userId],
      );
      const pollId = created.rows[0].pollId;
      for (let i = 0; i < labels.length; i++) {
        await client.query(
          `INSERT INTO poll_options (society_id, poll_id, label, position) VALUES ($1,$2,$3,$4)`,
          [ctx.societyId, pollId, requiredText(labels[i], 'Option', 120), i],
        );
      }
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'poll.created', 'poll', pollId, { options: labels.length });
      return created.rows[0];
    });
    void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['resident', 'committee_member', 'society_admin'] }, {
      title: 'New poll — please vote', body: question, data: { type: 'poll' },
    }, ctx.membership.userId);
    return poll;
  }

  async vote(ctx: TenantContext, pollId: string, body: Record<string, unknown>) {
    assertUuid(pollId, 'pollId');
    const optionId = assertUuid(body.optionId, 'optionId');
    const unitId = ctx.membership.unitId;
    if (!unitId) throw new BadRequestException('Link your flat first, then vote');
    try {
      return await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        const poll = await client.query(`SELECT is_closed AS "isClosed" FROM polls WHERE society_id = $1 AND id = $2`, [ctx.societyId, pollId]);
        if (!poll.rowCount) throw new NotFoundException('Poll not found');
        if (poll.rows[0].isClosed) throw new ConflictException('This poll is closed');
        const option = await client.query(`SELECT 1 FROM poll_options WHERE society_id = $1 AND id = $2 AND poll_id = $3`, [ctx.societyId, optionId, pollId]);
        if (!option.rowCount) throw new BadRequestException('Choose one of the options');
        await client.query(
          `INSERT INTO poll_votes (society_id, poll_id, option_id, unit_id, voted_by) VALUES ($1,$2,$3,$4,$5)`,
          [ctx.societyId, pollId, optionId, unitId, ctx.membership.userId],
        );
        return { voted: true };
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('Your flat has already voted in this poll');
      throw error;
    }
  }

  async setClosed(ctx: TenantContext, pollId: string, body: Record<string, unknown>) {
    requireRole(ctx, MANAGEMENT, 'Only the society office can close a poll');
    assertUuid(pollId, 'pollId');
    if (typeof body.isClosed !== 'boolean') throw new BadRequestException('isClosed must be true or false');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE polls SET is_closed = $3 WHERE society_id = $1 AND id = $2 RETURNING id AS "pollId", is_closed AS "isClosed"`,
        [ctx.societyId, pollId, body.isClosed],
      );
      if (!result.rowCount) throw new NotFoundException('Poll not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, body.isClosed ? 'poll.closed' : 'poll.reopened', 'poll', pollId);
      return result.rows[0];
    });
  }
}

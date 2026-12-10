import { Injectable, NotFoundException } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid, oneOf, requireRole, requiredText } from '../common/tenant-request';

const CATEGORIES = ['Parking', 'Maintenance', 'Gate & Security', 'General'] as const;
@Injectable()
export class RulesService {
  constructor(private readonly db: TenantDatabaseService) {}
  async list(ctx: TenantContext) {
    return this.db.withSociety(ctx.societyId, async client => {
      const result = await client.query(
        `SELECT id AS "ruleId", title, description, category, created_at AS "createdAt"
         FROM society_rules WHERE society_id=$1 ORDER BY category, lower(title)`,
        [ctx.societyId],
      );
      return { items: result.rows };
    });
  }
  async create(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ['society_admin'], 'Only the Society Admin can add rules');
    const title = requiredText(body.title, 'Title', 180);
    const description = requiredText(body.description, 'Description', 8000);
    const category = oneOf(body.category, CATEGORIES, 'category', 'General');
    return this.db.withSociety(ctx.societyId, async client => {
      const result = await client.query(
        `INSERT INTO society_rules(society_id,title,description,category,created_by)
         VALUES($1,$2,$3,$4,$5)
         RETURNING id AS "ruleId",title,description,category,created_at AS "createdAt"`,
        [ctx.societyId, title, description, category, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'rule.created', 'rule', result.rows[0].ruleId, { category });
      return result.rows[0];
    });
  }
  async remove(ctx: TenantContext, id: string) {
    requireRole(ctx, ['society_admin'], 'Only the Society Admin can delete rules');
    assertUuid(id, 'ruleId');
    return this.db.withSociety(ctx.societyId, async client => {
      const result = await client.query('DELETE FROM society_rules WHERE society_id=$1 AND id=$2 RETURNING id', [ctx.societyId, id]);
      if (!result.rowCount) throw new NotFoundException('Rule not found');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'rule.deleted', 'rule', id);
      return { success: true, ruleId: id };
    });
  }
}

import { Body, Controller, NotFoundException, Patch, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { TenantRequest, requireRole, requiredText, tenantContext } from '../common/tenant-request';
import { parseUnitLabelInput, saveUnitLabel, unitLabelFromRow } from '../common/unit-label';

/** Society Admin profile updates for the society selected by the verified X-Society-Id. */
@Controller('societies')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class SocietyProfileController {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  @Patch('current')
  async update(@Req() req: TenantRequest, @Body() body: {
    name?: unknown;
    unitType?: unknown;
    unitLabelGu?: unknown;
    unitLabelEn?: unknown;
    unitLabel?: unknown;
  }) {
    const ctx = tenantContext(req);
    requireRole(ctx, ['society_admin'], 'Only a Society Admin can update the society profile');
    const name = requiredText(body?.name, 'name', 180);
    const unitLabel = parseUnitLabelInput(body);

    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE societies
         SET name = $2
         WHERE id = $1
         RETURNING name AS "societyName", to_jsonb(societies) AS society_json`,
        [ctx.societyId, name],
      );
      if (!result.rowCount) throw new NotFoundException('Society not found');

      const savedLabel = unitLabel
        ? await saveUnitLabel(client, ctx.societyId, unitLabel)
        : unitLabelFromRow(result.rows[0]);
      return { societyName: result.rows[0].societyName, ...savedLabel };
    });
  }
}

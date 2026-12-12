import { Controller, Get, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { unitLabelFromRow } from '../common/unit-label';

/** Tells the mobile app who the signed-in person is in the chosen society. */
@Controller('society/me')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class SocietyMeController {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  @Get()
  async me(@Req() req: TenantRequest) {
    const ctx = tenantContext(req);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT s.name AS "societyName", to_jsonb(s) AS society_json, u.display_name AS "name", u.phone_e164 AS "phone", un.unit_number AS "unitNumber"
         FROM societies s
         JOIN users u ON u.id = $2
         LEFT JOIN units un ON un.id = $3::uuid AND un.society_id = s.id
         WHERE s.id = $1`,
        [ctx.societyId, ctx.membership.userId, ctx.membership.unitId],
      );
      const row = result.rows[0] ?? {};
      return {
        societyId: ctx.societyId, societyName: row.societyName ?? null, userId: ctx.membership.userId,
        name: row.name ?? null, phone: row.phone ?? null, role: ctx.membership.role === 'guard' ? 'SECURITY_GUARD' : ctx.membership.role,
        unitId: ctx.membership.unitId, unitNumber: row.unitNumber ?? null,
        // What this society calls its homes (Flat, Bungalow, House, Row-House or a custom word).
        ...unitLabelFromRow(row),
      };
    });
  }
}

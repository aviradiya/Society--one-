import { Controller, Get, Req, UnauthorizedException, UseGuards } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { claimPendingAccount } from './claim-pending-account';
import { unitLabelFromRow, UnitLabel } from '../common/unit-label';

interface AuthenticatedRequest extends Request {
  firebaseUser?: DecodedIdToken;
}

export interface MySociety {
  societyId: string;
  societyName: string;
  city: string | null;
  role: string;
  unitType: UnitLabel['unitType'];
  unitLabelGu: string;
  unitLabelEn: string;
}

/**
 * Lists the societies the signed-in person belongs to, so the app can open their society
 * right after login (new phone, reinstall, or a newly added Society Admin) without asking
 * for a Society ID. Needs only a Firebase login, not X-Society-Id.
 */
@Controller('me/societies')
@UseGuards(FirebaseAuthGuard)
export class MySocietiesController {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  @Get()
  async list(@Req() req: AuthenticatedRequest): Promise<{ items: MySociety[] }> {
    const uid = req.firebaseUser?.uid;
    if (!uid) throw new UnauthorizedException('Firebase identity is required');
    await claimPendingAccount(this.tenantDb, uid, req.firebaseUser?.phone_number);

    const items = await this.tenantDb.withoutTenant(async (client) => {
      const user = await client.query(`SELECT id FROM users WHERE firebase_uid = $1 AND status = 'active'`, [uid]);
      const userId = user.rows[0]?.id as string | undefined;
      if (!userId) return [];

      // memberships is protected per society (row-level security), so it can only be read with
      // one society selected at a time. societies itself is a global table.
      const societies = await client.query(
        `SELECT s.id, s.name, s.city, to_jsonb(s) AS society_json FROM societies s WHERE s.status IN ('pilot', 'active') ORDER BY s.name`,
      );
      const found: MySociety[] = [];
      for (const s of societies.rows as { id: string; name: string; city: string | null; society_json?: Record<string, unknown> }[]) {
        await client.query("SELECT set_config('app.current_society_id', $1, true)", [s.id]);
        const m = await client.query(
          `SELECT r.code AS role
           FROM memberships m JOIN roles r ON r.id = m.role_id
           WHERE m.user_id = $1 AND m.society_id = $2 AND m.status = 'active'
           ORDER BY CASE WHEN r.code = 'society_admin' THEN 0 ELSE 1 END, m.is_primary DESC
           LIMIT 1`,
          [userId, s.id],
        );
        if (m.rows[0]) found.push({ societyId: s.id, societyName: s.name, city: s.city, role: m.rows[0].role, ...unitLabelFromRow(s) });
      }
      return found;
    });
    return { items };
  }
}

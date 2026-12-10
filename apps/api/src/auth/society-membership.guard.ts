import { CanActivate, ExecutionContext, Injectable, BadRequestException, ForbiddenException, UnauthorizedException, ServiceUnavailableException } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { PlatformDatabaseService } from '../database/platform-database.service';
import { claimPendingAccount } from './claim-pending-account';

interface TenantRequest extends Request {
  firebaseUser?: DecodedIdToken;
  societyId?: string;
  membership?: { userId: string; role: string; unitId: string | null };
}

@Injectable()
export class SocietyMembershipGuard implements CanActivate {
  constructor(private readonly tenantDb: TenantDatabaseService, private readonly platformDb: PlatformDatabaseService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest<TenantRequest>();
    const uid = req.firebaseUser?.uid;
    if (!uid) throw new UnauthorizedException('Firebase identity is required');
    const societyId = req.header('x-society-id');
    const requestPath = req.path ?? req.url ?? '';
    const subscriptionAccess = requestPath.endsWith('/society/subscription') || requestPath.endsWith('/society/subscription/renewal-request');
    if (!societyId || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(societyId)) {
      throw new BadRequestException('A valid X-Society-Id is required');
    }

    await claimPendingAccount(this.tenantDb, uid, req.firebaseUser?.phone_number);

    let membership = await this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT u.id AS "userId", r.code AS role,
                -- A Society Admin who also has a resident membership keeps their flat.
                COALESCE(m.unit_id, (SELECT m2.unit_id FROM memberships m2
                                     WHERE m2.user_id = u.id AND m2.society_id = $2 AND m2.status = 'active' AND m2.unit_id IS NOT NULL
                                     ORDER BY m2.is_primary DESC, m2.joined_at ASC NULLS LAST LIMIT 1)) AS "unitId"
         FROM users u
         JOIN memberships m ON m.user_id = u.id
         JOIN roles r ON r.id = m.role_id
         JOIN societies s ON s.id = m.society_id
         WHERE u.firebase_uid = $1 AND u.status = 'active'
           AND m.society_id = $2 AND m.status = 'active'
           AND (s.status IN ('pilot', 'active') OR ($3::boolean AND s.subscription_status IN ('PAUSED','EXPIRED')))
         ORDER BY CASE WHEN r.code = 'society_admin' THEN 0 ELSE 1 END, m.is_primary DESC, m.joined_at ASC NULLS LAST
         LIMIT 1`,
        [uid, societyId, subscriptionAccess],
      );
      return result.rows[0] as { userId: string; role: string; unitId: string | null } | undefined;
    });
    if (!membership) {
      // A platform Super Admin can open any active society. The synthetic tenant role is
      // deliberately scoped to this request's X-Society-Id; platform endpoints remain separate.
      let isPlatformAdmin = false;
      try {
        isPlatformAdmin = await this.platformDb.withPlatformAccess(async (client) => {
          const result = await client.query(
            "SELECT 1 FROM platform_admins WHERE firebase_uid = $1 AND status = 'active' LIMIT 1",
            [uid],
          );
          return result.rowCount === 1;
        });
      } catch (error) {
        if (!(error instanceof ServiceUnavailableException)) throw error;
      }
      if (isPlatformAdmin) {
        const userId = await this.tenantDb.withoutTenant(async (client) => {
          const result = await client.query(
            "SELECT id FROM users WHERE firebase_uid = $1 AND status = 'active' LIMIT 1",
            [uid],
          );
          return result.rows[0]?.id as string | undefined;
        });
        if (userId) {
          membership = await this.tenantDb.withSociety(societyId, async (client) => {
            const result = await client.query(
              "SELECT id FROM societies WHERE id = $1 AND status IN ('pilot', 'active')",
              [societyId],
            );
            return result.rowCount ? { userId, role: 'society_admin', unitId: null } : undefined;
          });
        }
      }
    }
    if (!membership) throw new ForbiddenException('No active membership in this society, or the society account is paused. Please contact the society office.');
    req.societyId = societyId;
    req.membership = membership;
    return true;
  }
}

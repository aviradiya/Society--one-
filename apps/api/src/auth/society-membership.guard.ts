import { CanActivate, ExecutionContext, Injectable, BadRequestException, ForbiddenException, UnauthorizedException } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { TenantDatabaseService } from '../database/tenant-database.service';

interface TenantRequest extends Request {
  firebaseUser?: DecodedIdToken;
  societyId?: string;
  membership?: { userId: string; role: string; unitId: string | null };
}

@Injectable()
export class SocietyMembershipGuard implements CanActivate {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const req = context.switchToHttp().getRequest<TenantRequest>();
    const uid = req.firebaseUser?.uid;
    if (!uid) throw new UnauthorizedException('Firebase identity is required');
    const societyId = req.header('x-society-id');
    if (!societyId || !/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(societyId)) {
      throw new BadRequestException('A valid X-Society-Id is required');
    }

    await this.claimPendingAccount(uid, req.firebaseUser?.phone_number);

    const membership = await this.tenantDb.withSociety(societyId, async (client) => {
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
           AND s.status IN ('pilot', 'active')
         ORDER BY CASE WHEN r.code = 'society_admin' THEN 0 ELSE 1 END, m.is_primary DESC, m.joined_at ASC NULLS LAST
         LIMIT 1`,
        [uid, societyId],
      );
      return result.rows[0] as { userId: string; role: string; unitId: string | null } | undefined;
    });
    if (!membership) throw new ForbiddenException('No active membership in this society, or the society account is paused. Please contact the society office.');
    req.societyId = societyId;
    req.membership = membership;
    return true;
  }

  /**
   * An operator can pre-register someone (e.g. the first Society Admin) by phone before they
   * have ever logged in: their users row carries a 'pending:' placeholder instead of a
   * Firebase UID. The first time that phone number logs in, verified by Firebase OTP,
   * the placeholder is replaced with the real UID. A phone already linked to another UID
   * is never taken over.
   */
  private async claimPendingAccount(uid: string, phone?: string) {
    if (!phone || !/^\+[1-9]\d{7,14}$/.test(phone)) return;
    await this.tenantDb.withoutTenant((client) => client.query(
      `UPDATE users SET firebase_uid = $1
       WHERE phone_e164 = $2 AND firebase_uid LIKE 'pending:%'
         AND NOT EXISTS (SELECT 1 FROM users WHERE firebase_uid = $1)`,
      [uid, phone],
    ));
  }
}

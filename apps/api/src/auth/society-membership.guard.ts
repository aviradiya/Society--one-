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

    const membership = await this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT u.id AS "userId", r.code AS role, m.unit_id AS "unitId"
         FROM users u
         JOIN memberships m ON m.user_id = u.id
         JOIN roles r ON r.id = m.role_id
         WHERE u.firebase_uid = $1 AND u.status = 'active'
           AND m.society_id = $2 AND m.status = 'active'
         ORDER BY CASE WHEN r.code = 'society_admin' THEN 0 ELSE 1 END, m.is_primary DESC, m.joined_at ASC NULLS LAST
         LIMIT 1`,
        [uid, societyId],
      );
      return result.rows[0] as { userId: string; role: string; unitId: string | null } | undefined;
    });
    if (!membership) throw new ForbiddenException('No active membership in this society');
    req.societyId = societyId;
    req.membership = membership;
    return true;
  }
}

import { CanActivate, ExecutionContext, ForbiddenException, Injectable, UnauthorizedException } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { TenantDatabaseService } from '../database/tenant-database.service';

interface PlatformAdminRequest extends Request {
  firebaseUser?: DecodedIdToken;
}

@Injectable()
export class PlatformAdminGuard implements CanActivate {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const request = context.switchToHttp().getRequest<PlatformAdminRequest>();
    const uid = request.firebaseUser?.uid;
    if (!uid) throw new UnauthorizedException('Firebase identity is required');

    const allowed = await this.tenantDb.withoutTenant(async (client) => {
      const result = await client.query(
        `SELECT 1 FROM platform_admins WHERE firebase_uid = $1 AND status = 'active' LIMIT 1`,
        [uid],
      );
      return result.rowCount === 1;
    });
    if (!allowed) throw new ForbiddenException('Platform administrator access required');
    return true;
  }
}

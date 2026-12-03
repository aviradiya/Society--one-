import { BadRequestException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { DecodedIdToken } from 'firebase-admin/auth';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { InvitationOnboardingService } from './invitation-onboarding.service';

const INVITABLE_ROLES = new Set(['resident', 'committee_member', 'guard']);

@Injectable()
export class SocietyInvitationAdminService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  async create(input: {
    societyId: string;
    adminUserId: string;
    phoneE164: string;
    roleCode: string;
    unitId?: string | null;
    expiresInDays?: number;
  }): Promise<{ invitationId: string; secret: string; expiresAt: string }> {
    if (!/^\+[1-9][0-9]{7,14}$/.test(input.phoneE164)) {
      throw new BadRequestException('Phone number must be in E.164 format');
    }
    if (!INVITABLE_ROLES.has(input.roleCode)) {
      throw new BadRequestException('This role cannot be invited by a society admin');
    }
    const days = input.expiresInDays ?? 7;
    if (!Number.isInteger(days) || days < 1 || days > 30) {
      throw new BadRequestException('Invitation expiry must be between 1 and 30 days');
    }

    const secret = InvitationOnboardingService.createSecret();
    const tokenHash = InvitationOnboardingService.hashSecret(secret);
    return this.tenantDb.withSociety(input.societyId, async (client) => {
      const roleResult = await client.query('SELECT id FROM roles WHERE code = $1', [input.roleCode]);
      const roleId = roleResult.rows[0]?.id as string | undefined;
      if (!roleId) throw new BadRequestException('Unknown role');
      if (input.unitId) {
        const unit = await client.query('SELECT id FROM units WHERE society_id = $1 AND id = $2 AND status = \'active\'', [input.societyId, input.unitId]);
        if (!unit.rowCount) throw new BadRequestException('Selected flat does not belong to this society');
      }
      const result = await client.query(
        `INSERT INTO society_invitations
          (society_id, unit_id, phone_e164, role_id, token_hash, expires_at, invited_by)
         VALUES ($1, $2, $3, $4, $5, now() + ($6::int * interval '1 day'), $7)
         RETURNING id, expires_at`,
        [input.societyId, input.unitId ?? null, input.phoneE164, roleId, tokenHash, days, input.adminUserId],
      );
      return {
        invitationId: result.rows[0].id as string,
        secret,
        expiresAt: new Date(result.rows[0].expires_at).toISOString(),
      };
    });
  }

  async revoke(societyId: string, invitationId: string): Promise<void> {
    const result = await this.tenantDb.withSociety(societyId, (client) =>
      client.query(
        `UPDATE society_invitations SET revoked_at = now()
         WHERE id = $1 AND society_id = $2 AND redeemed_at IS NULL AND revoked_at IS NULL
         RETURNING id`,
        [invitationId, societyId],
      ),
    );
    if (!result.rowCount) throw new NotFoundException('Pending invitation not found');
  }
}

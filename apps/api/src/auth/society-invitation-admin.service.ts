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
    displayName?: string | null;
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
          (society_id, unit_id, phone_e164, role_id, token_hash, expires_at, invited_by, display_name)
         VALUES ($1, $2, $3, $4, $5, now() + ($6::int * interval '1 day'), $7, $8)
         RETURNING id, expires_at`,
        [input.societyId, input.unitId ?? null, input.phoneE164, roleId, tokenHash, days, input.adminUserId, input.displayName?.trim() || null],
      );
      return {
        invitationId: result.rows[0].id as string,
        secret,
        expiresAt: new Date(result.rows[0].expires_at).toISOString(),
      };
    });
  }

  async listMembers(societyId: string, page = 1, pageSize = 25, search?: string): Promise<{
    items: Array<{ membershipId: string; userId: string; name: string | null; phone: string; role: string; unit: string | null; status: string; joinedAt: string | null }>;
    page: number;
    pageSize: number;
  }> {
    const safePage = Number.isInteger(page) && page > 0 ? Math.min(page, 100000) : 1;
    const safeSize = Number.isInteger(pageSize) && pageSize > 0 ? Math.min(pageSize, 100) : 25;
    const offset = (safePage - 1) * safeSize;
    const term = search?.trim() ? `%${search.trim().slice(0, 80)}%` : null;
    return this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT m.id AS "membershipId", u.id AS "userId", u.display_name AS name,
                u.phone_e164 AS phone, r.code AS role, un.unit_number AS unit,
                m.status, m.joined_at AS "joinedAt"
         FROM memberships m
         JOIN users u ON u.id = m.user_id
         JOIN roles r ON r.id = m.role_id
         LEFT JOIN units un ON un.id = m.unit_id AND un.society_id = m.society_id
         WHERE m.society_id = $1
           AND ($2::text IS NULL OR u.display_name ILIKE $2 OR u.phone_e164 ILIKE $2 OR un.unit_number ILIKE $2 OR r.code ILIKE $2)
         ORDER BY CASE m.status WHEN 'active' THEN 0 WHEN 'invited' THEN 1 ELSE 2 END,
                  u.display_name NULLS LAST, u.phone_e164
         LIMIT $3 OFFSET $4`,
        [societyId, term, safeSize, offset],
      );
      return {
        items: result.rows.map((row) => ({
          membershipId: row.membershipId as string,
          userId: row.userId as string,
          name: row.name as string | null,
          phone: row.phone as string,
          role: row.role as string,
          unit: row.unit as string | null,
          status: row.status as string,
          joinedAt: row.joinedAt ? new Date(row.joinedAt).toISOString() : null,
        })),
        page: safePage,
        pageSize: safeSize,
      };
    });
  }

  async listInvitations(societyId: string, page = 1, pageSize = 25): Promise<{
    items: Array<{ invitationId: string; phone: string; role: string; unit: string | null; status: string; expiresAt: string; createdAt: string }>;
    page: number;
    pageSize: number;
  }> {
    const safePage = Number.isInteger(page) && page > 0 ? Math.min(page, 100000) : 1;
    const safeSize = Number.isInteger(pageSize) && pageSize > 0 ? Math.min(pageSize, 100) : 25;
    return this.tenantDb.withSociety(societyId, async (client) => {
      const result = await client.query(
        `SELECT i.id AS "invitationId", i.phone_e164 AS phone, r.code AS role,
                un.unit_number AS unit, i.expires_at AS "expiresAt",
                i.created_at AS "createdAt",
                CASE WHEN i.redeemed_at IS NOT NULL THEN 'redeemed'
                     WHEN i.revoked_at IS NOT NULL THEN 'revoked'
                     WHEN i.expires_at <= now() THEN 'expired'
                     ELSE 'pending' END AS status
         FROM society_invitations i
         JOIN roles r ON r.id = i.role_id
         LEFT JOIN units un ON un.id = i.unit_id AND un.society_id = i.society_id
         WHERE i.society_id = $1
         ORDER BY i.created_at DESC
         LIMIT $2 OFFSET $3`,
        [societyId, safeSize, (safePage - 1) * safeSize],
      );
      return {
        items: result.rows.map((row) => ({
          invitationId: row.invitationId as string,
          phone: row.phone as string,
          role: row.role as string,
          unit: row.unit as string | null,
          status: row.status as string,
          expiresAt: new Date(row.expiresAt).toISOString(),
          createdAt: new Date(row.createdAt).toISOString(),
        })),
        page: safePage,
        pageSize: safeSize,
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

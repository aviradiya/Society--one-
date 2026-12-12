import {
  BadRequestException, Body, Controller, Get, NotFoundException, Param, Patch, Post, Query, Req, UseGuards,
} from '@nestjs/common';
import { randomUUID, createHash, randomBytes } from 'crypto';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { PlatformAdminGuard } from './platform-admin.guard';
import { PlatformDatabaseService } from '../database/platform-database.service';
import { parseUnitLabelInput, saveUnitLabel, unitLabelFromRow } from '../common/unit-label';

type SocietyStatus = 'pilot' | 'active' | 'suspended' | 'archived';

function optionalText(
  value: unknown,
  field: string,
  maxLength: number,
  allowNull = false,
): string | null | undefined {
  if (value === undefined) return undefined;
  if (value === null && allowNull) return null;
  if (typeof value !== 'string') throw new BadRequestException(`${field} must be text`);
  const trimmed = value.trim();
  if (!trimmed && !allowNull) throw new BadRequestException(`${field} cannot be empty`);
  if (trimmed.length > maxLength) throw new BadRequestException(`${field} must be at most ${maxLength} characters`);
  return trimmed;
}

function assertObjectBody(body: unknown): asserts body is Record<string, unknown> {
  if (!body || typeof body !== 'object' || Array.isArray(body)) {
    throw new BadRequestException('Request body must be a JSON object');
  }
}

interface PlatformRequest extends Request { firebaseUser?: DecodedIdToken; }

@Controller('platform/societies')
@UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
export class PlatformSocietiesController {
  constructor(private readonly platformDb: PlatformDatabaseService, private readonly tenantDb: TenantDatabaseService) {}

  @Get()
  async list(@Query('q') q?: string) {
    if (q !== undefined && (typeof q !== 'string' || q.trim().length > 120)) {
      throw new BadRequestException('Search query must be at most 120 characters');
    }
    return this.platformDb.withPlatformAccess(async (client) => {
      await client.query("UPDATE societies SET subscription_status='EXPIRED' WHERE subscription_status = 'ACTIVE' AND valid_until <= now()");
      const result = await client.query(
        `SELECT s.id AS "societyId", s.name AS "societyName", s.slug, s.address, s.city,
                s.state, s.status, s.is_demo AS "isDemo", s.subscription_status AS "subscriptionStatus",
                s.valid_until AS "validUntil", c.id AS "companyId",
                c.name AS "companyName", c.status AS "companyStatus", s.created_at AS "createdAt",
                to_jsonb(s) AS society_json
         FROM societies s JOIN companies c ON c.id = s.company_id
         WHERE ($1::text IS NULL OR s.name ILIKE '%' || $1 || '%' OR c.name ILIKE '%' || $1 || '%')
         ORDER BY s.created_at DESC LIMIT 200`,
        [q?.trim() || null],
      );
      return {
        items: result.rows.map(({ society_json, ...row }) => ({ ...row, ...unitLabelFromRow({ society_json }) })),
      };
    });
  }

  @Post()
  async create(@Req() req: PlatformRequest, @Body() body: {
    companyName?: string; societyName?: string; address?: string; city?: string; state?: string; isDemo?: boolean;
    adminPhone?: string; flatNumber?: string; unitType?: string; unitLabelGu?: string; unitLabelEn?: string;
  }) {
    assertObjectBody(body);
    const unitLabel = parseUnitLabelInput(body);
    const companyName = optionalText(body.companyName, 'companyName', 160);
    const societyName = optionalText(body.societyName, 'societyName', 180);
    if (!companyName || !societyName) throw new BadRequestException('companyName and societyName are required');
    const address = optionalText(body.address, 'address', 500);
    if (!address) throw new BadRequestException('address is required');
    const city = optionalText(body.city, 'city', 100, true);
    const state = optionalText(body.state, 'state', 100) ?? 'Gujarat';
    const adminPhone = optionalText(body.adminPhone, 'adminPhone', 20);
    const flatNumber = optionalText(body.flatNumber, 'flatNumber', 40);
    if (!adminPhone || !/^\+[1-9][0-9]{7,14}$/.test(adminPhone)) throw new BadRequestException('Initial Society Admin phone must be in E.164 format');
    if (!flatNumber) throw new BadRequestException('Initial Society Admin flatNumber is required');
    if (!req.firebaseUser?.uid) throw new BadRequestException('Verified Firebase identity is required');
    if (body.isDemo !== undefined && typeof body.isDemo !== 'boolean') {
      throw new BadRequestException('isDemo must be a boolean');
    }
    const created = await this.platformDb.withPlatformAccess(async (client) => {
      const companySlug = `company-${randomUUID().slice(0, 8)}`;
      const societySlug = `${this.slugify(societyName).slice(0, 100) || 'society'}-${randomUUID().slice(0, 8)}`;
      const company = await client.query(
        `INSERT INTO companies (name, slug, status) VALUES ($1, $2, 'active') RETURNING id`,
        [companyName, companySlug],
      );
      const society = await client.query(
        `INSERT INTO societies (company_id, name, slug, address, city, state, status, is_demo, subscription_status, trial_ends_at, valid_until)
         VALUES ($1, $2, $3, $4, $5, $6, 'pilot', $7, 'PENDING_ACTIVATION', NULL, NULL)
         RETURNING id AS "societyId", name AS "societyName", slug, status`,
        [company.rows[0].id, societyName, societySlug, address || null, city || null, state, body.isDemo === true],
      );
      return { ...society.rows[0], companyId: company.rows[0].id };
    });
    if (unitLabel) {
      // Best effort: the society is still created if migration 022 is not applied yet.
      await this.platformDb.withPlatformAccess((client) => saveUnitLabel(client, created.societyId, unitLabel)).catch(() => undefined);
    }

    // The platform transaction must commit before tenant-scoped inserts so the
    // societies/units foreign keys are visible to the tenant DB connection.
    try {
      const platformUser = await this.tenantDb.withoutTenant(async (db) => {
        const found = await db.query(
          "SELECT id FROM users WHERE firebase_uid = $1 AND status = 'active' LIMIT 1",
          [req.firebaseUser!.uid],
        );
        return found.rows[0]?.id as string | undefined;
      });
      if (!platformUser) throw new BadRequestException('Your Super Admin account must sign in to DigiNest once before creating societies.');

      const onboarding = await this.tenantDb.withSociety(created.societyId, async (db) => {
        const roleRows = await db.query("SELECT id FROM roles WHERE code = 'society_admin' LIMIT 1");
        if (!roleRows.rows[0]) throw new BadRequestException('Society Admin role is not configured');
        const unit = await db.query(
          "INSERT INTO units (society_id, unit_number) VALUES ($1, $2) RETURNING id",
          [created.societyId, flatNumber],
        );
        const existingAdmin = await db.query(
          "SELECT id FROM users WHERE phone_e164 = $1 AND status = 'active' LIMIT 1",
          [adminPhone],
        );
        let invitationSecret: string | null = null;
        let adminAssigned = false;
        if (existingAdmin.rows[0]) {
          await db.query(
            `INSERT INTO memberships (society_id, user_id, unit_id, role_id, member_type, status, joined_at)
             VALUES ($1, $2, $3, $4, 'staff', 'active', now())
             ON CONFLICT (society_id, user_id, role_id) DO UPDATE
               SET unit_id = EXCLUDED.unit_id, status = 'active', joined_at = now()`,
            [created.societyId, existingAdmin.rows[0].id, unit.rows[0].id, roleRows.rows[0].id],
          );
          adminAssigned = true;
        } else {
          invitationSecret = randomBytes(32).toString('base64url');
          const tokenHash = createHash('sha256').update(invitationSecret, 'utf8').digest('hex');
          await db.query(
            `INSERT INTO society_invitations
              (society_id, unit_id, phone_e164, role_id, token_hash, expires_at, invited_by)
             VALUES ($1, $2, $3, $4, $5, now() + interval '7 days', $6)`,
            [created.societyId, unit.rows[0].id, adminPhone, roleRows.rows[0].id, tokenHash, platformUser],
          );
        }
        return { unitId: unit.rows[0].id, adminAssigned, invitationSecret };
      });
      return {
        ...created,
        ...(unitLabel ?? {}),
        initialAdmin: {
          phone: adminPhone, flatNumber, unitId: onboarding.unitId,
          status: onboarding.adminAssigned ? 'active' : 'invited',
        },
        ...(onboarding.invitationSecret ? {
          invitationSecret: onboarding.invitationSecret,
          invitationExpiresAt: new Date(Date.now() + 7 * 24 * 60 * 60 * 1000).toISOString(),
        } : {}),
      };
    } catch (error) {
      // Prevent a partially provisioned society from being used until its admin setup is repaired.
      await this.platformDb.withPlatformAccess((client) => client.query(
        "UPDATE societies SET status = 'suspended' WHERE id = $1",
        [created.societyId],
      ));
      throw error;
    }
  }

  @Patch(':societyId')
  async update(@Param('societyId') societyId: string, @Body() body: {
    name?: string; address?: string | null; city?: string | null; state?: string; status?: SocietyStatus; isDemo?: boolean; subscriptionAction?: 'activate' | 'extend' | 'pause'; days?: number;
    unitType?: string; unitLabelGu?: string; unitLabelEn?: string;
  }) {
    assertObjectBody(body);
    const unitLabel = parseUnitLabelInput(body);
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(societyId)) {
      throw new BadRequestException('Invalid societyId');
    }
    const name = optionalText(body.name, 'name', 180);
    const address = optionalText(body.address, 'address', 500, true);
    const city = optionalText(body.city, 'city', 100, true);
    const state = optionalText(body.state, 'state', 100);
    const allowed: SocietyStatus[] = ['pilot', 'active', 'suspended', 'archived'];
    if (body.status !== undefined && !allowed.includes(body.status)) {
      throw new BadRequestException('Invalid society status');
    }
    if (body.isDemo !== undefined && typeof body.isDemo !== 'boolean') {
      throw new BadRequestException('isDemo must be a boolean');
    }
    if (body.subscriptionAction !== undefined) {
      if (!['activate','extend','pause'].includes(body.subscriptionAction)) throw new BadRequestException('Invalid subscription action');
      if (body.subscriptionAction === 'extend' && (!Number.isInteger(body.days) || (body.days ?? 0) < 1 || (body.days ?? 0) > 3650)) {
        throw new BadRequestException('Extension must be between 1 and 3650 days');
      }
      return this.platformDb.withPlatformAccess(async (client) => {
        const result = await client.query(
          `UPDATE societies SET
             subscription_status = CASE WHEN $2='pause' THEN 'PAUSED' ELSE 'ACTIVE' END,
             valid_until = CASE
               WHEN $2='activate' THEN now() + interval '365 days'
               WHEN $2='extend' THEN GREATEST(COALESCE(valid_until,now()),now()) + ($3::int * interval '1 day')
               ELSE valid_until END,
             status = CASE WHEN $2='pause' THEN 'suspended' ELSE 'active' END
           WHERE id=$1
           RETURNING id AS "societyId",name AS "societyName",subscription_status AS "subscriptionStatus",
                     valid_until AS "validUntil"`,
          [societyId, body.subscriptionAction, body.days ?? 0],
        );
        if (!result.rowCount) throw new NotFoundException('Society not found');
        return result.rows[0];
      });
    }
    return this.platformDb.withPlatformAccess(async (client) => {
      const result = await client.query(
        `UPDATE societies SET
           name = COALESCE($2, name),
           address = CASE WHEN $3::boolean THEN $4 ELSE address END,
           city = CASE WHEN $5::boolean THEN $6 ELSE city END,
           state = COALESCE($7, state),
           status = COALESCE($8, status),
           is_demo = COALESCE($9, is_demo)
         WHERE id = $1
         RETURNING id AS "societyId", name AS "societyName", address, city, state, status, is_demo AS "isDemo"`,
        [societyId, name ?? null, body.address !== undefined, address ?? null,
          body.city !== undefined, city ?? null, state ?? null, body.status ?? null, body.isDemo ?? null],
      );
      if (!result.rows[0]) throw new NotFoundException('Society not found');
      if (unitLabel) return { ...result.rows[0], ...(await saveUnitLabel(client, societyId, unitLabel)) };
      return result.rows[0];
    });
  }

  private slugify(value: string): string {
    return value.toLowerCase().normalize('NFKD').replace(/[\\u0300-\\u036f]/g, '')
      .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  }
}

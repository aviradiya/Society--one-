import {
  BadRequestException, Body, Controller, Get, NotFoundException, Param, Patch, Post, Query, Req, UseGuards,
} from '@nestjs/common';
import { randomUUID } from 'crypto';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { PlatformAdminGuard } from './platform-admin.guard';
import { PlatformDatabaseService } from '../database/platform-database.service';
import { TenantDatabaseService } from '../database/tenant-database.service';

type SocietyStatus = 'pilot' | 'active' | 'suspended' | 'archived';
interface PlatformRequest extends Request { firebaseUser?: DecodedIdToken; }

function requiredText(value: unknown, field: string, maxLength: number): string {
  if (typeof value !== 'string' || !value.trim()) throw new BadRequestException(`${field} is required`);
  const result = value.trim();
  if (result.length > maxLength) throw new BadRequestException(`${field} must be at most ${maxLength} characters`);
  return result;
}
function optionalText(value: unknown, field: string, maxLength: number, allowNull = false): string | null | undefined {
  if (value === undefined) return undefined;
  if (value === null && allowNull) return null;
  if (typeof value !== 'string') throw new BadRequestException(`${field} must be text`);
  const trimmed = value.trim();
  if (!trimmed && !allowNull) throw new BadRequestException(`${field} cannot be empty`);
  if (trimmed.length > maxLength) throw new BadRequestException(`${field} must be at most ${maxLength} characters`);
  return trimmed;
}
function assertObjectBody(body: unknown): asserts body is Record<string, unknown> {
  if (!body || typeof body !== 'object' || Array.isArray(body)) throw new BadRequestException('Request body must be a JSON object');
}

@Controller('platform/societies')
@UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
export class PlatformSocietiesController {
  constructor(
    private readonly platformDb: PlatformDatabaseService,
    private readonly tenantDb: TenantDatabaseService,
  ) {}

  @Get()
  async list(@Query('q') q?: string) {
    if (q !== undefined && (typeof q !== 'string' || q.trim().length > 120)) {
      throw new BadRequestException('Search query must be at most 120 characters');
    }
    return this.platformDb.withPlatformAccess(async (client) => {
      const result = await client.query(
        `SELECT s.id AS "societyId", s.name AS "societyName", s.slug, s.address, s.city,
                s.state, s.status, s.is_demo AS "isDemo", c.id AS "companyId",
                c.name AS "companyName", c.status AS "companyStatus", s.created_at AS "createdAt"
         FROM societies s JOIN companies c ON c.id = s.company_id
         WHERE ($1::text IS NULL OR s.name ILIKE '%' || $1 || '%' OR c.name ILIKE '%' || $1 || '%')
         ORDER BY s.created_at DESC LIMIT 200`,
        [q?.trim() || null],
      );
      return { items: result.rows.map((row) => ({ ...row, role: 'super_admin' })) };
    });
  }

  @Post()
  async create(@Req() req: PlatformRequest, @Body() body: {
    companyName?: string; societyName?: string; name?: string; address?: string; city?: string;
    state?: string; isDemo?: boolean; adminPhone?: string; adminFlat?: string; adminName?: string;
  }) {
    assertObjectBody(body);
    const societyName = requiredText(body.societyName ?? body.name, 'societyName', 180);
    const companyName = optionalText(body.companyName, 'companyName', 160) ?? societyName;
    const address = optionalText(body.address, 'address', 500);
    const city = optionalText(body.city, 'city', 100);
    const state = optionalText(body.state, 'state', 100) ?? 'Gujarat';
    const adminPhone = requiredText(body.adminPhone, 'adminPhone', 20).replace(/[\s-]/g, '');
    const adminFlat = requiredText(body.adminFlat, 'adminFlat', 40);
    const adminName = optionalText(body.adminName, 'adminName', 160);
    if (!/^\+[1-9][0-9]{7,14}$/.test(adminPhone)) throw new BadRequestException('Initial Society Admin phone must be in E.164 format, e.g. +919876543210');
    if (body.isDemo !== undefined && typeof body.isDemo !== 'boolean') throw new BadRequestException('isDemo must be a boolean');
    const uid = req.firebaseUser?.uid;
    if (!uid) throw new BadRequestException('Verified Firebase identity is required');

    const created = await this.platformDb.withPlatformAccess(async (client) => {
      const companySlug = `company-${randomUUID().slice(0, 8)}`;
      const societySlug = `${this.slugify(societyName).slice(0, 100) || 'society'}-${randomUUID().slice(0, 8)}`;
      const company = await client.query(
        `INSERT INTO companies (name, slug, status) VALUES ($1, $2, 'active') RETURNING id`,
        [companyName],
      );
      const society = await client.query(
        `INSERT INTO societies (company_id, name, slug, address, city, state, status, is_demo)
         VALUES ($1, $2, $3, $4, $5, $6, 'pilot', $7)
         RETURNING id AS "societyId", name AS "societyName", slug, status, address, city`,
        [company.rows[0].id, societyName, societySlug, address || null, city || null, state, body.isDemo === true],
      );
      return { ...society.rows[0], companyId: company.rows[0].id };
    });

    try {
      await this.tenantDb.withoutTenant(async (client) => {
        const actor = await client.query(
          `INSERT INTO users(firebase_uid, phone_e164, display_name, email)
           VALUES ($1, $2, $3, $4)
           ON CONFLICT (firebase_uid) DO UPDATE
             SET display_name = COALESCE(EXCLUDED.display_name, users.display_name),
                 email = COALESCE(EXCLUDED.email, users.email)
           RETURNING id`,
          [uid, req.firebaseUser?.phone_number ?? `+1000000${uid.slice(-7)}`, req.firebaseUser?.name ?? null, req.firebaseUser?.email ?? null],
        );
        const existingAdmin = await client.query('SELECT id FROM users WHERE phone_e164 = $1', [adminPhone]);
        let adminUserId = existingAdmin.rows[0]?.id as string | undefined;
        if (!adminUserId) {
          const pending = await client.query(
            `INSERT INTO users(firebase_uid, phone_e164, display_name)
             VALUES ($1, $2, $3) RETURNING id`,
            [`pending:${randomUUID()}`, adminPhone, adminName ?? null],
          );
          adminUserId = pending.rows[0].id as string;
        } else if (adminName) {
          await client.query('UPDATE users SET display_name = COALESCE(display_name, $2) WHERE id = $1', [adminUserId, adminName]);
        }
        return { actorUserId: actor.rows[0].id as string, adminUserId };
      });

      await this.tenantDb.withSociety(created.societyId, async (client) => {
        const role = await client.query("SELECT id FROM roles WHERE code = 'society_admin'");
        if (!role.rows[0]) throw new Error('society_admin role is missing; apply the base role migration first');
        const unit = await client.query(
          `INSERT INTO units(society_id, unit_number, status) VALUES ($1, $2, 'active')
           ON CONFLICT (society_id, unit_number) DO UPDATE SET status = 'active'
           RETURNING id`,
          [created.societyId, adminFlat],
        );
        const admin = await client.query('SELECT id FROM users WHERE phone_e164 = $1', [adminPhone]);
        await client.query(
          `INSERT INTO memberships(society_id, user_id, unit_id, role_id, member_type, status, joined_at, is_primary)
           VALUES ($1, $2, $3, $4, 'other', 'active', now(), true)
           ON CONFLICT (society_id, user_id, role_id) DO UPDATE
             SET unit_id = EXCLUDED.unit_id, status = 'active', joined_at = COALESCE(memberships.joined_at, now())`,
          [created.societyId, admin.rows[0].id, unit.rows[0].id, role.rows[0].id],
        );
      });
    } catch (error) {
      // The platform record is retained for explicit retry/recovery; never silently report a partial setup as complete.
      throw error;
    }

    return { ...created, initialAdmin: { phone: adminPhone, flat: adminFlat, role: 'society_admin', status: 'active' } };
  }

  @Patch(':societyId')
  async update(@Param('societyId') societyId: string, @Body() body: {
    name?: string; address?: string | null; city?: string | null; state?: string; status?: SocietyStatus; isDemo?: boolean;
  }) {
    assertObjectBody(body);
    if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(societyId)) {
      throw new BadRequestException('Invalid societyId');
    }
    const name = optionalText(body.name, 'name', 180);
    const address = optionalText(body.address, 'address', 500, true);
    const city = optionalText(body.city, 'city', 100, true);
    const state = optionalText(body.state, 'state', 100);
    const allowed: SocietyStatus[] = ['pilot', 'active', 'suspended', 'archived'];
    if (body.status !== undefined && !allowed.includes(body.status)) throw new BadRequestException('Invalid society status');
    if (body.isDemo !== undefined && typeof body.isDemo !== 'boolean') throw new BadRequestException('isDemo must be a boolean');
    return this.platformDb.withPlatformAccess(async (client) => {
      const result = await client.query(
        `UPDATE societies SET name = COALESCE($2, name),
           address = CASE WHEN $3::boolean THEN $4 ELSE address END,
           city = CASE WHEN $5::boolean THEN $6 ELSE city END,
           state = COALESCE($7, state), status = COALESCE($8, status),
           is_demo = COALESCE($9, is_demo)
         WHERE id = $1
         RETURNING id AS "societyId", name AS "societyName", address, city, state, status, is_demo AS "isDemo"`,
        [societyId, name ?? null, body.address !== undefined, address ?? null,
          body.city !== undefined, city ?? null, state ?? null, body.status ?? null, body.isDemo ?? null],
      );
      if (!result.rows[0]) throw new NotFoundException('Society not found');
      return result.rows[0];
    });
  }

  private slugify(value: string): string {
    return value.toLowerCase().normalize('NFKD').replace(/[\u0300-\u036f]/g, '')
      .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  }
}

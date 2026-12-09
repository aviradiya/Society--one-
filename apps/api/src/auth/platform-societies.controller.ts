import {
  BadRequestException, Body, Controller, Get, NotFoundException, Param, Patch, Post, Query, UseGuards,
} from '@nestjs/common';
import { randomUUID } from 'crypto';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { PlatformAdminGuard } from './platform-admin.guard';
import { PlatformDatabaseService } from '../database/platform-database.service';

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

@Controller('platform/societies')
@UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
export class PlatformSocietiesController {
  constructor(private readonly platformDb: PlatformDatabaseService) {}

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
      return { items: result.rows };
    });
  }

  @Post()
  async create(@Body() body: {
    companyName?: string; societyName?: string; address?: string; city?: string; state?: string; isDemo?: boolean;
  }) {
    assertObjectBody(body);
    const companyName = optionalText(body.companyName, 'companyName', 160);
    const societyName = optionalText(body.societyName, 'societyName', 180);
    if (!companyName || !societyName) throw new BadRequestException('companyName and societyName are required');
    const address = optionalText(body.address, 'address', 500);
    const city = optionalText(body.city, 'city', 100);
    const state = optionalText(body.state, 'state', 100) ?? 'Gujarat';
    if (body.isDemo !== undefined && typeof body.isDemo !== 'boolean') {
      throw new BadRequestException('isDemo must be a boolean');
    }

    return this.platformDb.withPlatformAccess(async (client) => {
      const companySlug = `company-${randomUUID().slice(0, 8)}`;
      const societySlug = `${this.slugify(societyName).slice(0, 100) || 'society'}-${randomUUID().slice(0, 8)}`;
      const company = await client.query(
        `INSERT INTO companies (name, slug, status) VALUES ($1, $2, 'active') RETURNING id`,
        [companyName, companySlug],
      );
      const society = await client.query(
        `INSERT INTO societies (company_id, name, slug, address, city, state, status, is_demo)
         VALUES ($1, $2, $3, $4, $5, $6, 'pilot', $7)
         RETURNING id AS "societyId", name AS "societyName", slug, status`,
        [company.rows[0].id, societyName, societySlug, address || null, city || null, state, body.isDemo === true],
      );
      return {
        ...society.rows[0],
        companyId: company.rows[0].id,
        note: 'Society created in pilot status. Add its first Society Admin through the invitation/onboarding flow.',
      };
    });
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
    if (body.status !== undefined && !allowed.includes(body.status)) {
      throw new BadRequestException('Invalid society status');
    }
    if (body.isDemo !== undefined && typeof body.isDemo !== 'boolean') {
      throw new BadRequestException('isDemo must be a boolean');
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
      return result.rows[0];
    });
  }

  private slugify(value: string): string {
    return value.toLowerCase().normalize('NFKD').replace(/[\\u0300-\\u036f]/g, '')
      .replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
  }
}

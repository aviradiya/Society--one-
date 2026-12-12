import {
  BadRequestException, Body, Controller, ForbiddenException, Get, Logger, NotFoundException,
  Patch, Post, Req, UseGuards, Param,
} from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { randomUUID } from 'node:crypto';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { PlatformAdminGuard } from './platform-admin.guard';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { PlatformDatabaseService } from '../database/platform-database.service';
import { claimPendingAccount } from './claim-pending-account';
import { parseUnitLabelInput, saveUnitLabel, unitLabelFromRow } from '../common/unit-label';

interface AuthRequest extends Request {
  firebaseUser?: DecodedIdToken;
  societyId?: string;
  membership?: { userId: string; role: string; unitId: string | null };
  user?: { societyId?: string; society_id?: string };
}

const text = (v: unknown, field: string, max: number): string => {
  if (typeof v !== 'string' || !v.trim()) throw new BadRequestException(field + ' is required');
  if (v.trim().length > max) throw new BadRequestException(field + ' is too long');
  return v.trim();
};

/** Self-service onboarding and tenant-scoped society administration. */
@Controller()
export class OnboardingManagementController {
  private readonly logger = new Logger(OnboardingManagementController.name);
  constructor(private readonly tenant: TenantDatabaseService, private readonly platform: PlatformDatabaseService) {}

  @Post('societies/register')
  @UseGuards(FirebaseAuthGuard)
  async register(@Req() req: AuthRequest, @Body() body: {
    societyName?: string; cityAddress?: string; flatNumber?: string; presidentName?: string;
    unitType?: string; unitLabelGu?: string; unitLabelEn?: string;
  }) {
    const fb = req.firebaseUser;
    if (!fb?.uid || !fb.phone_number) throw new ForbiddenException('Verified phone login is required');
    const societyName = text(body.societyName, 'Society Name', 180);
    const cityAddress = text(body.cityAddress, 'City / Address', 500);
    const flatNumber = text(body.flatNumber, 'President Flat Number', 40);
    const presidentName = text(body.presidentName, 'President Name', 160);
    const unitLabel = parseUnitLabelInput(body as Record<string, unknown>);
    const isPlatformAdmin = await this.platform.withPlatformAccess(async (db) => {
      const result = await db.query("SELECT 1 FROM platform_admins WHERE firebase_uid=$1 AND status='active' LIMIT 1", [fb.uid]);
      return result.rowCount === 1;
    });
    if (isPlatformAdmin) throw new ForbiddenException('Platform Super Admin accounts cannot register as Society Admins');
    await claimPendingAccount(this.tenant, fb.uid, fb.phone_number);

    const user = await this.tenant.withoutTenant(async (db) => {
      const result = await db.query(
        `INSERT INTO users(firebase_uid, phone_e164, display_name, email)
         VALUES ($1,$2,$3,$4)
         ON CONFLICT (firebase_uid) DO UPDATE SET display_name = EXCLUDED.display_name
         WHERE users.phone_e164 = EXCLUDED.phone_e164
         RETURNING id`,
        [fb.uid, fb.phone_number, presidentName, fb.email ?? null],
      );
      if (!result.rows[0]) throw new ForbiddenException('This phone number is already linked to another account');
      return result.rows[0].id as string;
    });

    const created = await this.platform.withPlatformAccess(async (db) => {
      const company = await db.query(
        'INSERT INTO companies(name,slug,status) VALUES($1,$2,\'active\') RETURNING id',
        [societyName, 'company-' + randomUUID().slice(0, 12)],
      );
      const society = await db.query(
        `INSERT INTO societies(company_id,name,slug,address,city,status,subscription_status,trial_ends_at,valid_until)
         VALUES($1,$2,$3,$4,$5,'pilot','PENDING_ACTIVATION',NULL,NULL)
         RETURNING id,name`,
        [company.rows[0].id, societyName, societyName.toLowerCase().replace(/[^a-z0-9]+/g, '-') + '-' + randomUUID().slice(0, 8), cityAddress, cityAddress.slice(0, 100)],
      );
      return society.rows[0] as { id: string; name: string };
    });
    if (unitLabel) {
      // Best effort: a society is still created if the unit-label columns are not there yet.
      await this.platform.withPlatformAccess((db) => saveUnitLabel(db, created.id, unitLabel))
        .catch((error) => this.logger.warn(`Unit label not saved for society ${created.id}: ${(error as Error).message}`));
    }

    try {
      const membership = await this.tenant.withSociety(created.id, async (db) => {
        const roles = await db.query("SELECT id,code FROM roles WHERE code IN ('society_admin','resident')");
        const adminRole = roles.rows.find((r) => r.code === 'society_admin')?.id;
        const residentRole = roles.rows.find((r) => r.code === 'resident')?.id;
        if (!adminRole || !residentRole) throw new BadRequestException('Society roles are not configured');
        const unit = await db.query(
          'INSERT INTO units(society_id,unit_number) VALUES($1,$2) RETURNING id',
          [created.id, flatNumber],
        );
        await db.query(
          `INSERT INTO memberships(society_id,user_id,unit_id,role_id,member_type,status,is_primary,joined_at)
           VALUES($1,$2,$3,$4,'staff','active',true,now())
           ON CONFLICT(society_id,user_id,role_id) DO UPDATE SET unit_id=EXCLUDED.unit_id,status='active'`,
          [created.id, user, unit.rows[0].id, adminRole],
        );
        await db.query(
          `INSERT INTO memberships(society_id,user_id,unit_id,role_id,member_type,status,is_primary,joined_at)
           VALUES($1,$2,$3,$4,'owner','active',false,now())
           ON CONFLICT(society_id,user_id,role_id) DO UPDATE SET unit_id=EXCLUDED.unit_id,status='active'`,
          [created.id, user, unit.rows[0].id, residentRole],
        );
        return { unitId: unit.rows[0].id };
      });
      return { societyId: created.id, societyName: created.name, role: 'society_admin', unitId: membership.unitId, subscriptionStatus: 'PENDING_ACTIVATION', ...(unitLabel ?? {}) };
    } catch (error) {
      await this.platform.withPlatformAccess((db) => db.query("UPDATE societies SET status='suspended' WHERE id=$1", [created.id]));
      throw error;
    }
  }

  @Patch('societies/current')
  @UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
  async updateCurrent(@Req() req: AuthRequest, @Body() body: { name?: string; unitType?: string; unitLabelGu?: string; unitLabelEn?: string }) {
    if (req.membership?.role !== 'society_admin') throw new ForbiddenException('Only a Society Admin can edit the society profile');
    const unitLabel = parseUnitLabelInput(body as Record<string, unknown>);
    // The name is required unless this request only changes the unit type / label.
    const name = body?.name === undefined && unitLabel ? undefined : text(body?.name, 'Society name', 180);
    return this.tenant.withSociety(req.societyId!, async (db) => {
      const result = name === undefined
        ? await db.query('SELECT id AS "societyId",name AS "societyName" FROM societies WHERE id=$1', [req.societyId])
        : await db.query('UPDATE societies SET name=$2 WHERE id=$1 RETURNING id AS "societyId",name AS "societyName"', [req.societyId, name]);
      if (!result.rowCount) throw new NotFoundException('Society not found');
      if (unitLabel) await saveUnitLabel(db, req.societyId!, unitLabel);
      const current = await db.query('SELECT to_jsonb(s) AS society_json FROM societies s WHERE s.id=$1', [req.societyId]);
      return { ...result.rows[0], ...unitLabelFromRow(current.rows[0]) };
    });
  }

  @Post('societies/transfer-admin')
  @UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
  async transferAdmin(@Req() req: AuthRequest, @Body() body: { membershipId?: string }) {
    if (req.membership?.role !== 'society_admin') throw new ForbiddenException('Only the current Society Admin can transfer admin rights');
    const membershipId = text(body.membershipId, 'membershipId', 64);
    return this.tenant.withSociety(req.societyId!, async (db) => {
      const target = await db.query(
        `SELECT m.id,m.user_id,r.code FROM memberships m JOIN roles r ON r.id=m.role_id
         WHERE m.society_id=$1 AND m.id=$2 AND m.status='active' FOR UPDATE OF m`,
        [req.societyId, membershipId],
      );
      const row = target.rows[0];
      if (!row || row.user_id === req.membership!.userId) throw new BadRequestException('Choose another active member');
      if (row.code !== 'resident' && row.code !== 'committee_member') throw new BadRequestException('Only a resident or committee member can become Society Admin');
      const admin = await db.query("SELECT id FROM roles WHERE code='society_admin'");
      const resident = await db.query("SELECT id FROM roles WHERE code='resident'");
      if (!admin.rows[0] || !resident.rows[0]) throw new BadRequestException('Society roles are not configured');
      // Ensure the outgoing admin keeps a normal flat membership, then remove only the admin role.
      const outgoing = await db.query(
        "SELECT unit_id FROM memberships WHERE society_id=$1 AND user_id=$2 AND role_id=$3 AND status='active'",
        [req.societyId, req.membership!.userId, admin.rows[0].id],
      );
      if (outgoing.rows[0]) {
        await db.query(
          `INSERT INTO memberships(society_id,user_id,unit_id,role_id,member_type,status,joined_at)
           VALUES($1,$2,$3,$4,'owner','active',now())
           ON CONFLICT(society_id,user_id,role_id) DO UPDATE SET unit_id=COALESCE(memberships.unit_id,EXCLUDED.unit_id),status='active'`,
          [req.societyId, req.membership!.userId, outgoing.rows[0].unit_id, resident.rows[0].id],
        );
      }
      await db.query("DELETE FROM memberships WHERE society_id=$1 AND user_id=$2 AND role_id=$3",
        [req.societyId, req.membership!.userId, admin.rows[0].id]);
      await db.query("UPDATE memberships SET role_id=$3 WHERE society_id=$1 AND id=$2",
        [req.societyId, membershipId, admin.rows[0].id]);
      return { transferred: true, newAdminUserId: row.user_id };
    });
  }

  @Get('society/me')
  @UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
  async currentSociety(@Req() req: AuthRequest) {
    if (req.membership?.role !== 'society_admin') throw new ForbiddenException('Society Admin access required');
    return this.platform.withPlatformAccess(async (db) => {
      const result = await db.query('SELECT s.id AS "societyId",s.name AS "societyName",to_jsonb(s) AS society_json FROM societies s WHERE s.id=$1', [req.societyId]);
      if (!result.rows[0]) throw new NotFoundException('Society not found');
      const { society_json: _json, ...row } = result.rows[0];
      return { ...row, ...unitLabelFromRow(result.rows[0]) };
    });
  }

  @Get('society/subscription')
  @UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
  async subscription(@Req() req: AuthRequest) {
    if (req.membership?.role !== 'society_admin') throw new ForbiddenException('Society Admin access required');
    const societyId = req.societyId ?? req.user?.societyId ?? req.user?.society_id;
    const fallbackValidUntil = new Date(Date.now() + 365 * 24 * 60 * 60 * 1000).toISOString();
    const fallback = {
      status: 'ACTIVE',
      subscriptionStatus: 'ACTIVE',
      planName: 'DigiNest Annual Plan',
      annualFee: 3000,
      validUntil: fallbackValidUntil,
      remainingDays: 365,
    };
    if (!societyId) {
      this.logger.warn('Subscription lookup has no societyId in request context; returning safe default.');
      return fallback;
    }
    try {
      await this.platform.ensureSubscriptionColumns();
      return await this.platform.withPlatformAccess(async (db) => {
        await db.query(
          "UPDATE societies SET subscription_status='EXPIRED' WHERE id=$1 AND subscription_status = 'ACTIVE' AND valid_until <= now()",
          [societyId],
        );
        const result = await db.query(
          `SELECT subscription_status AS status,subscription_status AS "subscriptionStatus",
                  plan_name AS "planName",annual_fee AS "annualFee",valid_until AS "validUntil"
           FROM societies WHERE id=$1`,
          [societyId],
        );
        if (!result.rows[0]) return fallback;
        const row = result.rows[0];
        const validUntil = row.validUntil ?? fallbackValidUntil;
        return {
          status: row.status ?? 'ACTIVE',
          subscriptionStatus: row.subscriptionStatus ?? row.status ?? 'ACTIVE',
          planName: row.planName ?? 'DigiNest Annual Plan',
          annualFee: Number(row.annualFee ?? 3000),
          validUntil,
          remainingDays: Math.max(0, Math.ceil((new Date(validUntil).getTime() - Date.now()) / 86400000)),
        };
      });
    } catch (error) {
      this.logger.error(`Subscription lookup failed for society ${societyId}: ${error instanceof Error ? error.stack ?? error.message : String(error)}`);
      return fallback;
    }
  }

  @Post('society/subscription/renewal-request')
  @UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
  async requestSubscriptionRenewal(@Req() req: AuthRequest, @Body() body: { message?: string }) {
    if (req.membership?.role !== 'society_admin') throw new ForbiddenException('Society Admin access required');
    const message = typeof body.message === 'string' ? body.message.trim().slice(0, 1000) : null;
    return this.tenant.withSociety(req.societyId!, async (db) => {
      const existing = await db.query(
        "SELECT id FROM subscription_renewal_requests WHERE society_id=$1 AND status='pending' LIMIT 1",
        [req.societyId],
      );
      if (existing.rows[0]) return { requestId: existing.rows[0].id, status: 'pending', alreadyRequested: true };
      const result = await db.query(
        `INSERT INTO subscription_renewal_requests(society_id,requested_by,message)
         VALUES($1,$2,$3) RETURNING id AS "requestId",status`,
        [req.societyId, req.membership!.userId, message],
      );
      return result.rows[0];
    });
  }

  @Get('platform/subscription-requests')
  @UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
  async listSubscriptionRequests() {
    return this.platform.withPlatformAccess(async (db) => {
      const result = await db.query(
        `SELECT r.id AS "requestId",r.society_id AS "societyId",s.name AS "societyName",
                r.message,r.status,r.created_at AS "createdAt"
         FROM subscription_renewal_requests r
         JOIN societies s ON s.id=r.society_id
         ORDER BY CASE WHEN r.status='pending' THEN 0 ELSE 1 END,r.created_at DESC
         LIMIT 500`,
      );
      return { items: result.rows };
    });
  }

  @Patch('platform/subscription-requests/:requestId')
  @UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
  async resolveSubscriptionRequest(@Param('requestId') requestId: string, @Body() body: { status?: string }) {
    if (!/^[0-9a-f-]{36}$/i.test(requestId)) throw new BadRequestException('Invalid requestId');
    if (!['approved','rejected'].includes(body.status ?? '')) throw new BadRequestException('Status must be approved or rejected');
    return this.platform.withPlatformAccess(async (db) => {
      const result = await db.query(
        `UPDATE subscription_renewal_requests SET status=$2,resolved_at=now()
         WHERE id=$1 AND status='pending'
         RETURNING id AS "requestId",status`,
        [requestId, body.status],
      );
      if (!result.rowCount) throw new NotFoundException('Pending renewal request not found');
      return result.rows[0];
    });
  }

  @Get('platform/subscriptions')
  @UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
  async listSubscriptions() {
    return this.platform.withPlatformAccess(async (db) => {
      await db.query("UPDATE societies SET subscription_status='EXPIRED' WHERE subscription_status = 'ACTIVE' AND valid_until <= now()");
      const result = await db.query(
        `SELECT id AS "societyId",name AS "societyName",city,subscription_status AS "subscriptionStatus",
                plan_name AS "planName",annual_fee AS "annualFee",valid_until AS "validUntil"
         FROM societies ORDER BY created_at DESC LIMIT 500`,
      );
      return { items: result.rows };
    });
  }

  @Patch('platform/subscriptions/:societyId')
  @UseGuards(FirebaseAuthGuard, PlatformAdminGuard)
  async updateSubscription(@Param('societyId') societyId: string, @Body() body: { action?: string; days?: number }) {
    if (!/^[0-9a-f-]{36}$/i.test(societyId)) throw new BadRequestException('Invalid societyId');
    if (!['activate','extend','pause'].includes(body.action ?? '')) throw new BadRequestException('Action must be activate, extend or pause');
    if (body.action === 'extend' && (!Number.isInteger(body.days) || (body.days ?? 0) < 1 || (body.days ?? 0) > 3650)) {
      throw new BadRequestException('Extension must be between 1 and 3650 days');
    }
    return this.platform.withPlatformAccess(async (db) => {
      const result = await db.query(
        `UPDATE societies SET
           subscription_status = CASE WHEN $2='pause' THEN 'PAUSED' ELSE 'ACTIVE' END,
           plan_name = 'DigiNest Annual Plan',
           annual_fee = 3000,
           valid_until = CASE
             WHEN $2='activate' THEN now() + interval '365 days'
             WHEN $2='extend' THEN GREATEST(COALESCE(valid_until,now()),now()) + ($3::int * interval '1 day')
             ELSE valid_until END,
           status = CASE WHEN $2='pause' THEN 'suspended' ELSE 'active' END
         WHERE id=$1
         RETURNING id AS "societyId",name AS "societyName",subscription_status AS "subscriptionStatus",
                   plan_name AS "planName",annual_fee AS "annualFee",valid_until AS "validUntil"`,
        [societyId, body.action, body.days ?? 0],
      );
      if (!result.rowCount) throw new NotFoundException('Society not found');
      return result.rows[0];
    });
  }
}

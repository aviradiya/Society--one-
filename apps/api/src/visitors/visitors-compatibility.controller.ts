import { Body, Controller, Get, Param, Patch, Post, Query, Req, UseGuards, BadRequestException } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext, requireRole } from '../common/tenant-request';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { VisitorsService } from './visitors.service';

/**
 * Compatibility routes for the concise /api/v1/visitors contract.
 * They reuse the tenant-isolated visitor service and existing visitor table,
 * preserving photo storage, audit events, notifications and approval rules.
 */
@Controller('visitors')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class VisitorsCompatibilityController {
  constructor(
    private readonly visitors: VisitorsService,
    private readonly tenantDb: TenantDatabaseService,
  ) {}

  @Post()
  async create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    const ctx = tenantContext(req);
    let unitId = typeof body.unitId === 'string' ? body.unitId : '';
    const flatNumber = typeof body.flatNumber === 'string' ? body.flatNumber.trim() : '';
    if (!unitId && flatNumber) {
      unitId = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        const result = await client.query(
          `SELECT id FROM units WHERE society_id = $1 AND unit_number = $2 AND status = 'active' LIMIT 1`,
          [ctx.societyId, flatNumber],
        );
        return result.rows[0]?.id as string ?? '';
      });
    }
    if (!unitId) throw new BadRequestException('A valid flatNumber is required');
    const purpose = typeof body.purpose === 'string' ? body.purpose.trim() : '';
    const purposeType = purpose.toLowerCase();
    const visitorType = ['guest', 'delivery', 'cab', 'service'].includes(purposeType) ? purposeType : 'other';
    const phone = body.visitorPhone ?? body.phone;
    if (typeof phone !== 'string' || !phone.trim()) throw new BadRequestException('visitorPhone is required');
    const saved = await this.visitors.recordEntry(ctx, {
      ...body,
      unitId,
      phone,
      visitorType,
      purpose: purpose || visitorType,
    });
    return { ...saved, id: saved.visitorId, status: saved.approvalStatus.toUpperCase(), createdAt: saved.entryAt, flatNumber };
  }

  @Get('today')
  async today(@Req() req: TenantRequest, @Query('status') status?: string) {
    requireRole(tenantContext(req), ['guard', 'society_admin'], 'Only security guards and society admins can view today’s gate entries');
    const today = new Intl.DateTimeFormat('en-CA', {
      timeZone: 'Asia/Kolkata', year: 'numeric', month: '2-digit', day: '2-digit',
    }).format(new Date());
    return this.contractList(await this.visitors.list(tenantContext(req), { date: today, status, page: '1', pageSize: '100' }));
  }

  @Get('my-pending')
  async myPending(@Req() req: TenantRequest) {
    requireRole(tenantContext(req), ['resident', 'society_admin'], 'Only residents and society admins can view flat approvals');
    return this.contractList(await this.visitors.list(tenantContext(req), { mine: 'true', status: 'pending', page: '1', pageSize: '100' }));
  }

  private contractList(result: { items: Array<Record<string, any>>; page: number; pageSize: number }) {
    return {
      ...result,
      items: result.items.map((item) => ({
        ...item,
        id: item.visitorId,
        status: String(item.approvalStatus ?? '').toUpperCase(),
        flatNumber: item.unitNumber,
        visitorPhone: item.phone,
        createdAt: item.entryAt,
      })),
    };
  }

  @Get('passes')
  passes(@Req() req: TenantRequest, @Query('page') page?: string, @Query('pageSize') pageSize?: string) {
    return this.visitors.listPasses(tenantContext(req), { page, pageSize });
  }

  @Post('pre-approve')
  preApprove(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.createPass(tenantContext(req), body ?? {});
  }

  @Post('verify-pass')
  verifyPass(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.verifyPass(tenantContext(req), body ?? {});
  }

  @Patch(':id/respond')
  respond(@Req() req: TenantRequest, @Param('id') id: string, @Body() body: Record<string, unknown>) {
    requireRole(tenantContext(req), ['resident', 'society_admin'], 'Only residents and society admins can respond to visitor approvals');
    const status = String(body.status ?? '').toUpperCase();
    if (!['APPROVED', 'REJECTED'].includes(status)) {
      throw new BadRequestException('status must be APPROVED or REJECTED');
    }
    return this.visitors.decide(tenantContext(req), id, { decision: status.toLowerCase() });
  }
}

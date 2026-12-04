import { Body, Controller, Get, Param, Patch, Post, Query, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { VisitorsService } from './visitors.service';

@Controller('society/visitors')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class VisitorsController {
  constructor(private readonly visitors: VisitorsService) {}

  @Get()
  list(
    @Req() req: TenantRequest,
    @Query('status') status?: string, @Query('date') date?: string, @Query('inside') inside?: string,
    @Query('page') page?: string, @Query('pageSize') pageSize?: string,
  ) {
    return this.visitors.list(tenantContext(req), { status, date, inside, page, pageSize });
  }

  @Post()
  record(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.recordEntry(tenantContext(req), body ?? {});
  }

  @Patch(':visitorId/decision')
  decide(@Req() req: TenantRequest, @Param('visitorId') visitorId: string, @Body() body: Record<string, unknown>) {
    return this.visitors.decide(tenantContext(req), visitorId, body ?? {});
  }

  @Patch(':visitorId/exit')
  exit(@Req() req: TenantRequest, @Param('visitorId') visitorId: string) {
    return this.visitors.markExit(tenantContext(req), visitorId);
  }

  @Post('passes')
  createPass(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.createPass(tenantContext(req), body ?? {});
  }

  @Post('passes/redeem')
  redeemPass(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.visitors.redeemPass(tenantContext(req), body ?? {});
  }
}

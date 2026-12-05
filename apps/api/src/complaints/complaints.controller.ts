import { Body, Controller, Get, Param, Patch, Post, Query, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { ComplaintsService } from './complaints.service';

@Controller('society/complaints')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class ComplaintsController {
  constructor(private readonly complaints: ComplaintsService) {}

  @Get()
  list(@Req() req: TenantRequest, @Query('status') status?: string, @Query('page') page?: string, @Query('pageSize') pageSize?: string) {
    return this.complaints.list(tenantContext(req), { status, page, pageSize });
  }

  @Post()
  create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.complaints.create(tenantContext(req), body ?? {});
  }

  /** Must stay above ':complaintId' so "settings" is not read as an id. */
  @Get('settings')
  settings(@Req() req: TenantRequest) {
    return this.complaints.getSettings(tenantContext(req));
  }

  @Patch('settings')
  setSettings(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.complaints.setSettings(tenantContext(req), body ?? {});
  }

  @Get(':complaintId')
  get(@Req() req: TenantRequest, @Param('complaintId') complaintId: string) {
    return this.complaints.get(tenantContext(req), complaintId);
  }

  @Post(':complaintId/comments')
  comment(@Req() req: TenantRequest, @Param('complaintId') complaintId: string, @Body() body: Record<string, unknown>) {
    return this.complaints.addComment(tenantContext(req), complaintId, body ?? {});
  }

  @Patch(':complaintId/status')
  status(@Req() req: TenantRequest, @Param('complaintId') complaintId: string, @Body() body: Record<string, unknown>) {
    return this.complaints.updateStatus(tenantContext(req), complaintId, body ?? {});
  }
}

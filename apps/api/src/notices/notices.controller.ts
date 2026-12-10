import { Body, Controller, Get, Param, Patch, Post, Query, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { NoticesService } from './notices.service';

@Controller('society/notices')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class NoticesController {
  constructor(private readonly notices: NoticesService) {}

  @Get()
  list(@Req() req: TenantRequest, @Query('page') page?: string, @Query('pageSize') pageSize?: string, @Query('includeAll') includeAll?: string) {
    return this.notices.list(tenantContext(req), { page, pageSize, includeAll });
  }

  @Post()
  create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.notices.create(tenantContext(req), body ?? {});
  }

  @Patch(':noticeId/publish')
  publish(@Req() req: TenantRequest, @Param('noticeId') noticeId: string) {
    return this.notices.publish(tenantContext(req), noticeId);
  }

  @Patch(':noticeId/withdraw')
  withdraw(@Req() req: TenantRequest, @Param('noticeId') noticeId: string) {
    return this.notices.withdraw(tenantContext(req), noticeId);
  }
}

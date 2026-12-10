import { Body, Controller, Delete, Get, Param, Post, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { RulesService } from './rules.service';

@Controller('rules')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class RulesController {
  constructor(private readonly rules: RulesService) {}
  @Get() list(@Req() req: TenantRequest) { return this.rules.list(tenantContext(req)); }
  @Post() create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) { return this.rules.create(tenantContext(req), body ?? {}); }
  @Delete(':id') remove(@Req() req: TenantRequest, @Param('id') id: string) { return this.rules.remove(tenantContext(req), id); }
}

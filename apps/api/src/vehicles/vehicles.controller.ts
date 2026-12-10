import { Body, Controller, Delete, Get, Param, Post, Query, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { VehiclesService } from './vehicles.service';

@Controller('vehicles')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class VehiclesController {
  constructor(private readonly vehicles: VehiclesService) {}

  @Get()
  list(@Req() req: TenantRequest, @Query('search') search?: string) {
    return this.vehicles.list(tenantContext(req), search);
  }

  @Post()
  create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.vehicles.create(tenantContext(req), body ?? {});
  }

  @Delete(':id')
  remove(@Req() req: TenantRequest, @Param('id') id: string) {
    return this.vehicles.remove(tenantContext(req), id);
  }
}

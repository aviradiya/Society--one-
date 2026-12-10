import { Body, Controller, Get, Param, Patch, Post, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { AmenityBookingsService } from './amenity-bookings.service';

@Controller('amenity-bookings')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class AmenityBookingsController {
  constructor(private readonly bookings: AmenityBookingsService) {}
  @Get() list(@Req() req: TenantRequest) { return this.bookings.list(tenantContext(req)); }
  @Post() create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) { return this.bookings.create(tenantContext(req), body ?? {}); }
  @Patch(':id/approve') approve(@Req() req: TenantRequest, @Param('id') id: string) { return this.bookings.review(tenantContext(req), id, 'APPROVED'); }
  @Patch(':id/reject') reject(@Req() req: TenantRequest, @Param('id') id: string) { return this.bookings.review(tenantContext(req), id, 'REJECTED'); }
}

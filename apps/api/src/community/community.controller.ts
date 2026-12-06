import { Body, Controller, Delete, Get, Param, Patch, Post, Query, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { VehiclesService } from './vehicles.service';
import { AmenitiesService } from './amenities.service';
import { RemindersService } from './reminders.service';
import { PollsService } from './polls.service';

@Controller('society')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class CommunityController {
  constructor(
    private readonly vehicles: VehiclesService,
    private readonly amenities: AmenitiesService,
    private readonly reminders: RemindersService,
    private readonly polls: PollsService,
  ) {}

  // ── Vehicles / parking ──
  @Get('vehicles')
  listVehicles(@Req() req: TenantRequest, @Query('search') search?: string) {
    return this.vehicles.list(tenantContext(req), { search });
  }

  @Post('vehicles')
  addVehicle(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.vehicles.add(tenantContext(req), body ?? {});
  }

  @Delete('vehicles/:vehicleId')
  removeVehicle(@Req() req: TenantRequest, @Param('vehicleId') vehicleId: string) {
    return this.vehicles.remove(tenantContext(req), vehicleId);
  }

  // ── Amenities + bookings ──
  @Get('amenities')
  listAmenities(@Req() req: TenantRequest) {
    return this.amenities.listAmenities(tenantContext(req));
  }

  @Post('amenities')
  createAmenity(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.amenities.createAmenity(tenantContext(req), body ?? {});
  }

  @Patch('amenities/:amenityId')
  setAmenityActive(@Req() req: TenantRequest, @Param('amenityId') amenityId: string, @Body() body: Record<string, unknown>) {
    return this.amenities.setAmenityActive(tenantContext(req), amenityId, body ?? {});
  }

  @Get('amenity-bookings')
  listBookings(@Req() req: TenantRequest, @Query('amenityId') amenityId?: string) {
    return this.amenities.listBookings(tenantContext(req), { amenityId });
  }

  @Post('amenity-bookings')
  book(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.amenities.book(tenantContext(req), body ?? {});
  }

  @Delete('amenity-bookings/:bookingId')
  cancelBooking(@Req() req: TenantRequest, @Param('bookingId') bookingId: string) {
    return this.amenities.cancel(tenantContext(req), bookingId);
  }

  // ── Maintenance reminders (office only) ──
  @Get('reminders')
  listReminders(@Req() req: TenantRequest) {
    return this.reminders.list(tenantContext(req));
  }

  @Post('reminders')
  createReminder(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.reminders.create(tenantContext(req), body ?? {});
  }

  @Patch('reminders/:reminderId/done')
  markReminderDone(@Req() req: TenantRequest, @Param('reminderId') reminderId: string) {
    return this.reminders.markDone(tenantContext(req), reminderId);
  }

  @Patch('reminders/:reminderId')
  updateReminder(@Req() req: TenantRequest, @Param('reminderId') reminderId: string, @Body() body: Record<string, unknown>) {
    return this.reminders.update(tenantContext(req), reminderId, body ?? {});
  }

  // ── Polls / voting ──
  @Get('polls')
  listPolls(@Req() req: TenantRequest) {
    return this.polls.list(tenantContext(req));
  }

  @Post('polls')
  createPoll(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.polls.create(tenantContext(req), body ?? {});
  }

  @Post('polls/:pollId/vote')
  vote(@Req() req: TenantRequest, @Param('pollId') pollId: string, @Body() body: Record<string, unknown>) {
    return this.polls.vote(tenantContext(req), pollId, body ?? {});
  }

  @Patch('polls/:pollId')
  setPollClosed(@Req() req: TenantRequest, @Param('pollId') pollId: string, @Body() body: Record<string, unknown>) {
    return this.polls.setClosed(tenantContext(req), pollId, body ?? {});
  }
}

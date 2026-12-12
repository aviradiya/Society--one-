import { Body, Controller, ForbiddenException, Get, Param, Patch, Post, Query, Req, UseGuards, BadRequestException } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { SocietyUnitsService } from './society-units.service';

interface SocietyUnitRequest extends Request {
  firebaseUser?: DecodedIdToken;
  societyId?: string;
  membership?: { userId: string; role: string; unitId: string | null };
}

@Controller('society/units')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class SocietyUnitsController {
  constructor(private readonly units: SocietyUnitsService) {}

  private assertAdmin(req: SocietyUnitRequest) {
    if (req.membership?.role !== 'society_admin') throw new ForbiddenException('Only a Society Admin can manage flats');
  }

  /** Any member: flat numbers only (no names or phone numbers). */
  @Get('directory')
  async directory(@Req() req: SocietyUnitRequest) {
    if (!req.membership) throw new ForbiddenException('Membership required');
    return this.units.directory(req.societyId!);
  }

  @Get()
  async list(@Req() req: SocietyUnitRequest, @Query('page') page?: string, @Query('pageSize') pageSize?: string, @Query('search') search?: string) {
    // Gate staff need the flat list to record visitors; residents do not.
    if (!['society_admin', 'committee_member', 'guard'].includes(req.membership?.role ?? '')) {
      throw new ForbiddenException('You do not have permission to view the flat list');
    }
    return this.units.list(req.societyId!, Number(page ?? 1), Number(pageSize ?? 50), search);
  }

  @Post()
  async create(@Req() req: SocietyUnitRequest, @Body() body: { unitNumber?: string; blockId?: string | null; floorNumber?: number | null; areaSqft?: number | null }) {
    this.assertAdmin(req);
    if (!body.unitNumber) throw new BadRequestException('Flat number is required');
    return this.units.create(req.societyId!, body as { unitNumber: string; blockId?: string | null; floorNumber?: number | null; areaSqft?: number | null });
  }

  /** Many flats at once: { units: [{ unitNumber, floorNumber?, areaSqft? }] }, up to 500. */
  @Post('bulk')
  async createMany(@Req() req: SocietyUnitRequest, @Body() body: { units?: unknown }) {
    this.assertAdmin(req);
    return this.units.createMany(req.societyId!, body?.units);
  }

  /** Change a flat / bungalow number, e.g. "A-101" → "1". Members, bills and visitors stay linked. */
  @Patch(':unitId')
  async rename(@Req() req: SocietyUnitRequest, @Param('unitId') unitId: string, @Body() body: { unitNumber?: unknown }) {
    this.assertAdmin(req);
    if (!/^[0-9a-f-]{36}$/i.test(unitId)) throw new BadRequestException('Invalid flat');
    if (typeof body?.unitNumber !== 'string') throw new BadRequestException('Flat number is required');
    return this.units.rename(req.societyId!, unitId, body.unitNumber);
  }

  @Patch(':unitId/status')
  async setStatus(@Req() req: SocietyUnitRequest, @Param('unitId') unitId: string, @Body() body: { status?: string }) {
    this.assertAdmin(req);
    if (body.status !== 'active' && body.status !== 'inactive') throw new BadRequestException('Status must be active or inactive');
    return this.units.setStatus(req.societyId!, unitId, body.status);
  }

  /** { status: 'inactive' } removes someone who left; 'active' brings them back. */
  @Patch('members/:membershipId/status')
  async setMemberStatus(@Req() req: SocietyUnitRequest, @Param('membershipId') membershipId: string, @Body() body: { status?: string }) {
    this.assertAdmin(req);
    if (!/^[0-9a-f-]{36}$/i.test(membershipId)) throw new BadRequestException('Invalid member');
    if (body.status !== 'active' && body.status !== 'inactive') throw new BadRequestException('Status must be active or inactive');
    return this.units.setMemberStatus(req.societyId!, req.membership!.userId, membershipId, body.status);
  }

  @Patch('members/:membershipId/flat')
  async assignMember(@Req() req: SocietyUnitRequest, @Param('membershipId') membershipId: string, @Body() body: { unitId?: string | null }) {
    this.assertAdmin(req);
    if (body.unitId !== null && typeof body.unitId !== 'string') throw new BadRequestException('unitId must be a flat UUID or null');
    return this.units.assignMember(req.societyId!, membershipId, body.unitId ?? null);
  }
}

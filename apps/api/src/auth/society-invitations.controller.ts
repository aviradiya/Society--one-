import {
  Body, Controller, Delete, Get, Param, Post, Query, Req, UseGuards, BadRequestException, ForbiddenException,
} from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { SocietyInvitationAdminService } from './society-invitation-admin.service';

interface SocietyAdminRequest extends Request {
  firebaseUser?: DecodedIdToken;
  societyId?: string;
  membership?: { userId: string; role: string; unitId: string | null };
}

@Controller('society/invitations')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class SocietyInvitationsController {
  constructor(private readonly invitations: SocietyInvitationAdminService) {}

  @Get('members')
  async listMembers(@Req() req: SocietyAdminRequest, @Query('page') page?: string, @Query('pageSize') pageSize?: string, @Query('search') search?: string) {
    if (req.membership?.role !== 'society_admin') {
      throw new ForbiddenException('Only a Society Admin can view the member directory');
    }
    return this.invitations.listMembers(req.societyId!, Number(page ?? 1), Number(pageSize ?? 25), search);
  }

  @Get()
  async listInvitations(@Req() req: SocietyAdminRequest, @Query('page') page?: string, @Query('pageSize') pageSize?: string) {
    if (req.membership?.role !== 'society_admin') {
      throw new ForbiddenException('Only a Society Admin can view invitations');
    }
    return this.invitations.listInvitations(req.societyId!, Number(page ?? 1), Number(pageSize ?? 25));
  }

  @Post()
  async create(@Req() req: SocietyAdminRequest, @Body() body: {
    phoneE164?: string;
    roleCode?: string;
    displayName?: string;
    unitId?: string | null;
    expiresInDays?: number;
  }) {
    if (req.membership?.role !== 'society_admin') {
      throw new ForbiddenException('Only a Society Admin can invite members');
    }
    if (!body.phoneE164 || !body.roleCode) {
      throw new BadRequestException('Phone number and role are required');
    }
    const result = await this.invitations.create({
      societyId: req.societyId!,
      adminUserId: req.membership.userId,
      phoneE164: body.phoneE164,
      roleCode: body.roleCode,
      displayName: body.displayName,
      unitId: body.unitId,
      expiresInDays: body.expiresInDays,
    });
    // The raw secret is returned once only. Store/share it securely with the invitee.
    return result;
  }

  @Delete(':invitationId')
  async revoke(@Req() req: SocietyAdminRequest, @Param('invitationId') invitationId: string) {
    if (req.membership?.role !== 'society_admin') {
      throw new ForbiddenException('Only a Society Admin can revoke invitations');
    }
    await this.invitations.revoke(req.societyId!, invitationId);
    return { revoked: true };
  }
}

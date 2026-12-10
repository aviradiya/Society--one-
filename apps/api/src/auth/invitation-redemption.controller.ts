import { Body, Controller, Post, Req, UseGuards, BadRequestException } from '@nestjs/common';
import { Request } from 'express';
import { DecodedIdToken } from 'firebase-admin/auth';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { InvitationOnboardingService } from './invitation-onboarding.service';

interface FirebaseRequest extends Request {
  firebaseUser?: DecodedIdToken;
}

@Controller('society/invitations')
@UseGuards(FirebaseAuthGuard)
export class InvitationRedemptionController {
  constructor(private readonly onboarding: InvitationOnboardingService) {}

  @Post('redeem')
  async redeem(@Req() req: FirebaseRequest, @Body() body: { secret?: string }) {
    if (!body.secret) throw new BadRequestException('Invitation secret is required');
    return this.onboarding.redeem(body.secret, req.firebaseUser!);
  }
}

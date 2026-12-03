import { Module } from '@nestjs/common';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { DatabaseModule } from '../database/database.module';
import { InvitationOnboardingService } from './invitation-onboarding.service';
import { SocietyInvitationAdminService } from './society-invitation-admin.service';
import { SocietyInvitationsController } from './society-invitations.controller';
import { InvitationRedemptionController } from './invitation-redemption.controller';

@Module({
  imports: [DatabaseModule],
  controllers: [SocietyInvitationsController, InvitationRedemptionController],
  providers: [FirebaseAuthGuard, SocietyMembershipGuard, InvitationOnboardingService, SocietyInvitationAdminService],
  exports: [FirebaseAuthGuard, SocietyMembershipGuard, InvitationOnboardingService, SocietyInvitationAdminService],
})
export class AuthModule {}

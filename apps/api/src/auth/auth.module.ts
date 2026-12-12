import { Module } from '@nestjs/common';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { DatabaseModule } from '../database/database.module';
import { InvitationOnboardingService } from './invitation-onboarding.service';
import { SocietyInvitationAdminService } from './society-invitation-admin.service';
import { SocietyInvitationsController } from './society-invitations.controller';
import { InvitationRedemptionController } from './invitation-redemption.controller';
import { SocietyUnitsService } from './society-units.service';
import { SocietyUnitsController } from './society-units.controller';
import { SocietyMeController } from './society-me.controller';
import { SocietyProfileController } from './society-profile.controller';
import { MySocietiesController } from './my-societies.controller';
import { PlatformAdminGuard } from './platform-admin.guard';
import { PlatformSocietiesController } from './platform-societies.controller';
import { OnboardingManagementController } from './onboarding-management.controller';

@Module({
  imports: [DatabaseModule],
  controllers: [SocietyInvitationsController, InvitationRedemptionController, SocietyUnitsController, SocietyMeController, SocietyProfileController, MySocietiesController, PlatformSocietiesController, OnboardingManagementController],
  providers: [FirebaseAuthGuard, SocietyMembershipGuard, PlatformAdminGuard, InvitationOnboardingService, SocietyInvitationAdminService, SocietyUnitsService],
  exports: [FirebaseAuthGuard, SocietyMembershipGuard, PlatformAdminGuard, InvitationOnboardingService, SocietyInvitationAdminService, SocietyUnitsService],
})
export class AuthModule {}

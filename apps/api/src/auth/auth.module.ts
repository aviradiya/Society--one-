import { Module } from '@nestjs/common';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { DatabaseModule } from '../database/database.module';
import { InvitationOnboardingService } from './invitation-onboarding.service';

@Module({
  imports: [DatabaseModule],
  providers: [FirebaseAuthGuard, SocietyMembershipGuard, InvitationOnboardingService],
  exports: [FirebaseAuthGuard, SocietyMembershipGuard, InvitationOnboardingService],
})
export class AuthModule {}

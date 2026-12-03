import { Module } from '@nestjs/common';
import { FirebaseAuthGuard } from './firebase-auth.guard';
import { SocietyMembershipGuard } from './society-membership.guard';
import { DatabaseModule } from '../database/database.module';

@Module({
  imports: [DatabaseModule],
  providers: [FirebaseAuthGuard, SocietyMembershipGuard],
  exports: [FirebaseAuthGuard, SocietyMembershipGuard],
})
export class AuthModule {}

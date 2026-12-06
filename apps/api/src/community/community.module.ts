import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { NotificationsModule } from '../notifications/notifications.module';
import { CommunityController } from './community.controller';
import { VehiclesService } from './vehicles.service';
import { AmenitiesService } from './amenities.service';
import { RemindersService } from './reminders.service';
import { PollsService } from './polls.service';

@Module({
  imports: [AuthModule, DatabaseModule, NotificationsModule],
  controllers: [CommunityController],
  providers: [VehiclesService, AmenitiesService, RemindersService, PollsService],
})
export class CommunityModule {}

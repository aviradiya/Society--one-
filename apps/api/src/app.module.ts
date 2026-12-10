import { Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { HealthModule } from './health/health.module';
import { AuthModule } from './auth/auth.module';
import { DatabaseModule } from './database/database.module';
import { ComplaintsModule } from './complaints/complaints.module';
import { NoticesModule } from './notices/notices.module';
import { VisitorsModule } from './visitors/visitors.module';
import { BillingModule } from './billing/billing.module';
import { NotificationsModule } from './notifications/notifications.module';
import { PollsModule } from './polls/polls.module';
import { VehiclesModule } from './vehicles/vehicles.module';
import { RulesModule } from './rules/rules.module';
import { AmenityBookingsModule } from './amenity-bookings/amenity-bookings.module';

@Module({
  imports: [
    ConfigModule.forRoot({ isGlobal: true }),
    AuthModule, DatabaseModule, HealthModule,
    NotificationsModule, ComplaintsModule, NoticesModule, VisitorsModule, BillingModule, PollsModule, VehiclesModule, RulesModule, AmenityBookingsModule,
  ],
})
export class AppModule {}

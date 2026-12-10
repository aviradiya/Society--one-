import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { AmenityBookingsController } from './amenity-bookings.controller';
import { AmenityBookingsService } from './amenity-bookings.service';

@Module({ imports: [AuthModule, DatabaseModule], controllers: [AmenityBookingsController], providers: [AmenityBookingsService] })
export class AmenityBookingsModule {}

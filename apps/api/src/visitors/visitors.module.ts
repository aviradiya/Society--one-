import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { VisitorsController } from './visitors.controller';
import { VisitorsCompatibilityController } from './visitors-compatibility.controller';
import { VisitorsService } from './visitors.service';
import { PhotoStorageService } from './photo-storage.service';

@Module({
  imports: [AuthModule, DatabaseModule],
  controllers: [VisitorsController, VisitorsCompatibilityController],
  providers: [VisitorsService, PhotoStorageService],
})
export class VisitorsModule {}

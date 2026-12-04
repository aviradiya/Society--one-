import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { NoticesController } from './notices.controller';
import { NoticesService } from './notices.service';

@Module({
  imports: [AuthModule, DatabaseModule],
  controllers: [NoticesController],
  providers: [NoticesService],
})
export class NoticesModule {}

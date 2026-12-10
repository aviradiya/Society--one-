import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { PollsController } from './polls.controller';
import { PollsService } from './polls.service';
@Module({imports:[AuthModule,DatabaseModule],controllers:[PollsController],providers:[PollsService]})
export class PollsModule {}
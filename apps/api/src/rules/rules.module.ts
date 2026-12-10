import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { RulesController } from './rules.controller';
import { RulesService } from './rules.service';

@Module({ imports: [AuthModule, DatabaseModule], controllers: [RulesController], providers: [RulesService] })
export class RulesModule {}

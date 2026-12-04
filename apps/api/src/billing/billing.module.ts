import { Module } from '@nestjs/common';
import { AuthModule } from '../auth/auth.module';
import { DatabaseModule } from '../database/database.module';
import { BillingController, ExpensesController } from './billing.controller';
import { BillingService } from './billing.service';
import { ExpensesService } from './expenses.service';

@Module({
  imports: [AuthModule, DatabaseModule],
  controllers: [BillingController, ExpensesController],
  providers: [BillingService, ExpensesService],
  exports: [BillingService],
})
export class BillingModule {}

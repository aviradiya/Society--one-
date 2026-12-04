import { Body, Controller, Headers, HttpCode, Module, Post, RawBodyRequest, Req, UseGuards } from '@nestjs/common';
import { Request } from 'express';
import { AuthModule } from '../auth/auth.module';
import { BillingModule } from '../billing/billing.module';
import { DatabaseModule } from '../database/database.module';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { RazorpayService } from './razorpay.service';

@Controller('society/billing/online')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class OnlinePaymentsController {
  constructor(private readonly razorpay: RazorpayService) {}

  @Post('order')
  order(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.razorpay.createOrder(tenantContext(req), body ?? {});
  }

  @Post('confirm')
  confirm(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.razorpay.confirmFromCheckout(tenantContext(req), body ?? {});
  }
}

@Controller('webhooks')
export class RazorpayWebhookController {
  constructor(private readonly razorpay: RazorpayService) {}

  @Post('razorpay')
  @HttpCode(200)
  webhook(@Req() req: RawBodyRequest<Request>, @Headers('x-razorpay-signature') signature?: string) {
    return this.razorpay.handleWebhook(req.rawBody, signature);
  }
}

@Module({
  imports: [AuthModule, DatabaseModule, BillingModule],
  controllers: [OnlinePaymentsController, RazorpayWebhookController],
  providers: [RazorpayService],
})
export class PaymentsModule {}

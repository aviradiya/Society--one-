import { Body, Controller, Get, Param, Patch, Post, Query, Req, UseGuards } from '@nestjs/common';
import { FirebaseAuthGuard } from '../auth/firebase-auth.guard';
import { SocietyMembershipGuard } from '../auth/society-membership.guard';
import { TenantRequest, tenantContext } from '../common/tenant-request';
import { BillingService } from './billing.service';
import { ExpensesService } from './expenses.service';

@Controller('society/billing')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class BillingController {
  constructor(private readonly billing: BillingService) {}

  @Get('charge-heads')
  chargeHeads(@Req() req: TenantRequest) {
    return this.billing.listChargeHeads(tenantContext(req));
  }

  @Post('charge-heads')
  createChargeHead(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.billing.createChargeHead(tenantContext(req), body ?? {});
  }

  @Patch('charge-heads/:chargeHeadId')
  setChargeHeadActive(@Req() req: TenantRequest, @Param('chargeHeadId') id: string, @Body() body: Record<string, unknown>) {
    return this.billing.setChargeHeadActive(tenantContext(req), id, body ?? {});
  }

  @Get('upi-settings')
  upiSettings(@Req() req: TenantRequest) {
    return this.billing.getUpiSettings(tenantContext(req));
  }

  @Patch('upi-settings')
  setUpiSettings(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.billing.setUpiSettings(tenantContext(req), body ?? {});
  }

  @Get('invoices/:invoiceId/upi')
  upiLink(@Req() req: TenantRequest, @Param('invoiceId') invoiceId: string) {
    return this.billing.upiPaymentLink(tenantContext(req), invoiceId);
  }

  @Post('invoices/generate')
  generate(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.billing.generateInvoices(tenantContext(req), body ?? {});
  }

  @Get('invoices')
  invoices(
    @Req() req: TenantRequest, @Query('period') period?: string, @Query('status') status?: string,
    @Query('page') page?: string, @Query('pageSize') pageSize?: string, @Query('mine') mine?: string,
  ) {
    return this.billing.listInvoices(tenantContext(req), { period, status, mine, page, pageSize });
  }

  @Get('invoices/:invoiceId')
  invoice(@Req() req: TenantRequest, @Param('invoiceId') invoiceId: string) {
    return this.billing.getInvoice(tenantContext(req), invoiceId);
  }

  @Patch('invoices/:invoiceId/void')
  voidInvoice(@Req() req: TenantRequest, @Param('invoiceId') invoiceId: string, @Body() body: Record<string, unknown>) {
    return this.billing.voidInvoice(tenantContext(req), invoiceId, body ?? {});
  }

  @Get('payments')
  payments(@Req() req: TenantRequest, @Query('status') status?: string, @Query('from') from?: string, @Query('to') to?: string, @Query('page') page?: string, @Query('pageSize') pageSize?: string) {
    return this.billing.listPayments(tenantContext(req), { status, from, to, page, pageSize });
  }

  @Post('payments')
  recordPayment(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.billing.recordPayment(tenantContext(req), body ?? {});
  }

  @Patch('payments/:paymentId/verify')
  verify(@Req() req: TenantRequest, @Param('paymentId') paymentId: string) {
    return this.billing.verifyPayment(tenantContext(req), paymentId);
  }

  @Patch('payments/:paymentId/reject')
  reject(@Req() req: TenantRequest, @Param('paymentId') paymentId: string, @Body() body: Record<string, unknown>) {
    return this.billing.rejectPayment(tenantContext(req), paymentId, body ?? {});
  }
}

@Controller('society')
@UseGuards(FirebaseAuthGuard, SocietyMembershipGuard)
export class ExpensesController {
  constructor(private readonly expenses: ExpensesService) {}

  @Get('expenses')
  list(
    @Req() req: TenantRequest, @Query('from') from?: string, @Query('to') to?: string, @Query('category') category?: string,
    @Query('page') page?: string, @Query('pageSize') pageSize?: string,
  ) {
    return this.expenses.list(tenantContext(req), { from, to, category, page, pageSize });
  }

  @Post('expenses')
  create(@Req() req: TenantRequest, @Body() body: Record<string, unknown>) {
    return this.expenses.create(tenantContext(req), body ?? {});
  }

  /** A wrong entry is cancelled, not deleted: it stays for the audit trail but leaves lists and reports. */
  @Patch('expenses/:expenseId/cancel')
  cancel(@Req() req: TenantRequest, @Param('expenseId') expenseId: string, @Body() body: Record<string, unknown>) {
    return this.expenses.cancel(tenantContext(req), expenseId, body ?? {});
  }

  @Get('reports/summary')
  summary(@Req() req: TenantRequest, @Query('from') from?: string, @Query('to') to?: string) {
    return this.expenses.summary(tenantContext(req), { from, to });
  }
}

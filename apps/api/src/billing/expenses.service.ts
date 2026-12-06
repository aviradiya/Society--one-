import { BadRequestException, ConflictException, Injectable, NotFoundException } from '@nestjs/common';
import { PoolClient } from 'pg';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  MANAGEMENT_ROLES, TenantContext, assertUuid, isoDate, optionalIsoDate, optionalText, pagination, positivePaise, requireRole, requiredText,
} from '../common/tenant-request';

/** Defaults to the current Indian financial year (1 April – 31 March). */
export function defaultRange(today = new Date()) {
  const year = today.getUTCMonth() >= 3 ? today.getUTCFullYear() : today.getUTCFullYear() - 1;
  return { from: `${year}-04-01`, to: `${year + 1}-03-31` };
}

@Injectable()
export class ExpensesService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  /** Cancelling needs database update 008. Until it is applied, everything else keeps working. */
  private cancelColumn?: { present: boolean; checkedAt: number };
  private async canCancel(client: PoolClient): Promise<boolean> {
    if (this.cancelColumn && (this.cancelColumn.present || Date.now() - this.cancelColumn.checkedAt < 60_000)) return this.cancelColumn.present;
    const found = await client.query(
      `SELECT 1 FROM information_schema.columns WHERE table_name = 'expenses' AND column_name = 'cancelled_at'`,
    );
    this.cancelColumn = { present: (found.rowCount ?? 0) > 0, checkedAt: Date.now() };
    return this.cancelColumn.present;
  }

  async list(ctx: TenantContext, query: { from?: string; to?: string; category?: string; page?: string; pageSize?: string }) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can view expenses');
    const { page, pageSize, offset } = pagination(query.page, query.pageSize, 50);
    const range = defaultRange();
    const from = optionalIsoDate(query.from, 'from') ?? range.from;
    const to = optionalIsoDate(query.to, 'to') ?? range.to;
    const category = optionalText(query.category, 'category', 100);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const live = (await this.canCancel(client)) ? 'AND e.cancelled_at IS NULL' : '';
      const result = await client.query(
        `SELECT e.id AS "expenseId", e.category, e.description, e.amount_paise::bigint AS "amountPaise", e.expense_date AS "expenseDate",
                e.vendor_name AS "vendorName", e.payment_method AS "paymentMethod", e.utr_reference AS "utrReference", u.display_name AS "createdByName", e.created_at AS "createdAt"
         FROM expenses e LEFT JOIN users u ON u.id = e.created_by
         WHERE e.society_id = $1 AND e.expense_date BETWEEN $2::date AND $3::date AND ($4::text IS NULL OR e.category = $4) ${live}
         ORDER BY e.expense_date DESC, e.created_at DESC
         LIMIT $5 OFFSET $6`,
        [ctx.societyId, from, to, category, pageSize, offset],
      );
      return { items: result.rows.map((r) => ({ ...r, amountPaise: Number(r.amountPaise) })), page, pageSize, from, to };
    });
  }

  async create(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can add expenses');
    const category = requiredText(body.category, 'Category', 100);
    const description = requiredText(body.description, 'Description', 1000);
    const amount = positivePaise(body.amountPaise, 'amountPaise');
    const expenseDate = isoDate(body.expenseDate, 'expenseDate');
    const tomorrow = new Date(Date.now() + 86_400_000).toISOString().slice(0, 10);
    if (expenseDate > tomorrow) throw new BadRequestException('Expense date cannot be in the future');
    const vendorName = requiredText(body.vendorName, 'Agency / Vendor', 160);
    const paymentMethod = body.paymentMethod === 'upi' ? 'upi' : body.paymentMethod === 'cash' || body.paymentMethod == null ? 'cash' : null;
    if (!paymentMethod) throw new BadRequestException('Payment mode must be Cash or UPI');
    const utrReference = optionalText(body.utrReference, 'UTR reference', 100);
    if (paymentMethod === 'upi' && !utrReference) throw new BadRequestException('UTR reference is required for UPI expenses');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO expenses (society_id, category, description, amount_paise, expense_date, vendor_name, payment_method, utr_reference, created_by)
         VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9)
         RETURNING id AS "expenseId", category, amount_paise::bigint AS "amountPaise", expense_date AS "expenseDate", vendor_name AS "vendorName", payment_method AS "paymentMethod", utr_reference AS "utrReference"`,
        [ctx.societyId, category, description, amount, expenseDate, vendorName, paymentMethod, utrReference, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'expense.created', 'expense', result.rows[0].expenseId, { category, amount, vendorName, paymentMethod, utrReference });
      return { ...result.rows[0], amountPaise: amount };
    });
  }

  async cancel(ctx: TenantContext, expenseId: string, body: Record<string, unknown>) {
    requireRole(ctx, ['society_admin'], 'Only a Society Admin can cancel an expense');
    assertUuid(expenseId, 'expenseId');
    const reason = requiredText(body.reason, 'Reason', 300);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      if (!(await this.canCancel(client))) {
        throw new ConflictException('Cancelling expenses needs a database update (migration 008). Please ask the app admin to run it.');
      }
      const result = await client.query(
        `UPDATE expenses SET cancelled_at = now(), cancelled_by = $3, cancel_reason = $4
         WHERE society_id = $1 AND id = $2 AND cancelled_at IS NULL
         RETURNING id AS "expenseId", amount_paise::bigint AS "amountPaise", category`,
        [ctx.societyId, expenseId, ctx.membership.userId, reason],
      );
      if (!result.rowCount) throw new NotFoundException('Expense not found or already cancelled');
      const row = result.rows[0];
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'expense.cancelled', 'expense', expenseId, {
        reason, amount: Number(row.amountPaise), category: row.category,
      });
      return { expenseId: row.expenseId as string, cancelled: true };
    });
  }

  /** Income vs expense summary for the society office. */
  async summary(ctx: TenantContext, query: { from?: string; to?: string }) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can view reports');
    const range = defaultRange();
    const from = optionalIsoDate(query.from, 'from') ?? range.from;
    const to = optionalIsoDate(query.to, 'to') ?? range.to;
    if (from > to) throw new BadRequestException('"from" date must be before "to" date');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const liveExpense = (await this.canCancel(client)) ? 'AND cancelled_at IS NULL' : '';
      const billed = await client.query(
        `SELECT COALESCE(sum(total_paise),0)::bigint AS total, count(*)::int AS count FROM invoices
         WHERE society_id = $1 AND status <> 'void' AND billing_period BETWEEN date_trunc('month', $2::date)::date AND $3::date`,
        [ctx.societyId, from, to],
      );
      const collected = await client.query(
        `SELECT COALESCE(sum(amount_paise),0)::bigint AS total, count(*)::int AS count FROM payments
         WHERE society_id = $1 AND status = 'verified'
           AND (received_at AT TIME ZONE 'Asia/Kolkata')::date BETWEEN $2::date AND $3::date`,
        [ctx.societyId, from, to],
      );
      const pendingVerification = await client.query(
        `SELECT COALESCE(sum(amount_paise),0)::bigint AS total, count(*)::int AS count FROM payments
         WHERE society_id = $1 AND status IN ('pending','claimed')`,
        [ctx.societyId],
      );
      const expenses = await client.query(
        `SELECT category, COALESCE(sum(amount_paise),0)::bigint AS total FROM expenses
         WHERE society_id = $1 AND expense_date BETWEEN $2::date AND $3::date ${liveExpense}
         GROUP BY category ORDER BY total DESC`,
        [ctx.societyId, from, to],
      );
      const outstanding = await client.query(
        `SELECT COALESCE(sum(due),0)::bigint AS total, count(DISTINCT unit_id)::int AS units FROM (
           SELECT i.unit_id, i.total_paise - COALESCE((SELECT sum(p.amount_paise) FROM payments p
             WHERE p.society_id = i.society_id AND p.invoice_id = i.id AND p.status = 'verified'), 0) AS due
           FROM invoices i WHERE i.society_id = $1 AND i.status <> 'void'
         ) d WHERE due > 0`,
        [ctx.societyId],
      );
      const expenseByCategory = expenses.rows.map((r) => ({ category: r.category as string, totalPaise: Number(r.total) }));
      const expenseTotal = expenseByCategory.reduce((sum, r) => sum + r.totalPaise, 0);
      const collectedTotal = Number(collected.rows[0].total);
      return {
        from, to,
        billedPaise: Number(billed.rows[0].total), invoiceCount: billed.rows[0].count,
        collectedPaise: collectedTotal, verifiedPaymentCount: collected.rows[0].count,
        pendingVerificationPaise: Number(pendingVerification.rows[0].total), pendingVerificationCount: pendingVerification.rows[0].count,
        expensePaise: expenseTotal, expenseByCategory,
        netPaise: collectedTotal - expenseTotal,
        outstandingPaise: Number(outstanding.rows[0].total), unitsWithDues: outstanding.rows[0].units,
      };
    });
  }
}

import { BadRequestException, Injectable } from '@nestjs/common';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  MANAGEMENT_ROLES, TenantContext, isoDate, optionalIsoDate, optionalText, pagination, positivePaise, requireRole, requiredText,
} from '../common/tenant-request';

/** Defaults to the current Indian financial year (1 April – 31 March). */
export function defaultRange(today = new Date()) {
  const year = today.getUTCMonth() >= 3 ? today.getUTCFullYear() : today.getUTCFullYear() - 1;
  return { from: `${year}-04-01`, to: `${year + 1}-03-31` };
}

@Injectable()
export class ExpensesService {
  constructor(private readonly tenantDb: TenantDatabaseService) {}

  async list(ctx: TenantContext, query: { from?: string; to?: string; category?: string; page?: string; pageSize?: string }) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can view expenses');
    const { page, pageSize, offset } = pagination(query.page, query.pageSize, 50);
    const range = defaultRange();
    const from = optionalIsoDate(query.from, 'from') ?? range.from;
    const to = optionalIsoDate(query.to, 'to') ?? range.to;
    const category = optionalText(query.category, 'category', 100);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT e.id AS "expenseId", e.category, e.description, e.amount_paise::bigint AS "amountPaise", e.expense_date AS "expenseDate",
                e.vendor_name AS "vendorName", u.display_name AS "createdByName", e.created_at AS "createdAt"
         FROM expenses e LEFT JOIN users u ON u.id = e.created_by
         WHERE e.society_id = $1 AND e.expense_date BETWEEN $2::date AND $3::date AND ($4::text IS NULL OR e.category = $4)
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
    const vendorName = optionalText(body.vendorName, 'Vendor', 160);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO expenses (society_id, category, description, amount_paise, expense_date, vendor_name, created_by)
         VALUES ($1,$2,$3,$4,$5,$6,$7)
         RETURNING id AS "expenseId", category, amount_paise::bigint AS "amountPaise", expense_date AS "expenseDate"`,
        [ctx.societyId, category, description, amount, expenseDate, vendorName, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'expense.created', 'expense', result.rows[0].expenseId, { category, amount });
      return { ...result.rows[0], amountPaise: amount };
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
         WHERE society_id = $1 AND expense_date BETWEEN $2::date AND $3::date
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

import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException, Optional } from '@nestjs/common';
import { NotificationsService } from '../notifications/notifications.service';
import { PoolClient } from 'pg';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { writeAudit } from '../common/audit';
import {
  MANAGEMENT_ROLES, TenantContext, assertUuid, isManagement, isoDate, nonNegativePaise, oneOf, optionalText, pagination,
  positivePaise, requireRole, requiredText,
} from '../common/tenant-request';

export const PAYMENT_METHODS = ['upi', 'cash', 'cheque', 'bank_transfer', 'other'] as const;
export const CALCULATION_METHODS = ['fixed', 'per_sqft'] as const;
const ADMIN_ONLY = ['society_admin'] as const;
const PERIOD_RE = /^(\d{4})-(0[1-9]|1[0-2])$/;
export const UPI_ID_RE = /^[A-Za-z0-9._-]{2,256}@[A-Za-z][A-Za-z0-9]{1,63}$/;
/** A UPI transaction's bank reference (UTR / RRN) is 12 digits. */
export const UPI_UTR_RE = /^\d{12}$/;

/**
 * Standard UPI deep link (NPCI "upi://pay"). Opens GPay / PhonePe / Paytm / BHIM
 * with the society's UPI ID, the exact amount and the bill number pre-filled.
 */
export function buildUpiUri(input: { upiId: string; payeeName: string; amountPaise: number; note: string }) {
  const params = new URLSearchParams({
    pa: input.upiId,
    pn: input.payeeName,
    am: (input.amountPaise / 100).toFixed(2),
    cu: 'INR',
    tn: input.note.slice(0, 50),
  });
  return `upi://pay?${params.toString().replace(/\+/g, '%20')}`;
}

export interface ChargeHead { id: string; name: string; calculationMethod: string; defaultAmountPaise: string | number }
export interface BillableUnit { id: string; unitNumber: string; areaSqft: string | number | null }

/** Pure calculation so it can be tested without a database. Per-sq.ft. amounts are rounded to the nearest paisa. */
export function calculateInvoiceItems(unit: BillableUnit, heads: ChargeHead[]) {
  const items: Array<{ chargeHeadId: string; description: string; quantity: number; unitAmountPaise: number; amountPaise: number }> = [];
  for (const head of heads) {
    const rate = Number(head.defaultAmountPaise);
    if (head.calculationMethod === 'fixed') {
      if (rate > 0) items.push({ chargeHeadId: head.id, description: head.name, quantity: 1, unitAmountPaise: rate, amountPaise: rate });
    } else if (head.calculationMethod === 'per_sqft') {
      const area = unit.areaSqft === null ? NaN : Number(unit.areaSqft);
      if (!Number.isFinite(area) || area <= 0) return { items: [], missingArea: true };
      const amount = Math.round(area * rate);
      if (amount > 0) items.push({ chargeHeadId: head.id, description: `${head.name} (${area} sq.ft.)`, quantity: area, unitAmountPaise: rate, amountPaise: amount });
    }
  }
  return { items, missingArea: false };
}

export function parsePeriod(value: unknown) {
  if (typeof value !== 'string' || !PERIOD_RE.test(value)) throw new BadRequestException('billingPeriod must be in YYYY-MM format');
  return { periodDate: `${value}-01`, compact: value.replace('-', '') };
}

/** Status shown to people: an unpaid invoice past its due date reads as overdue. */
const EFFECTIVE_STATUS = `CASE WHEN i.status IN ('issued','part_paid') AND i.due_date < CURRENT_DATE THEN 'overdue' ELSE i.status END`;
const PAID_SUBQUERY = `COALESCE((SELECT sum(p.amount_paise) FROM payments p
  WHERE p.society_id = i.society_id AND p.invoice_id = i.id AND p.status = 'verified'), 0)`;
/** Reported by the flat (UTR entered) but not yet checked by the office. */
const CLAIMED_SUBQUERY = `COALESCE((SELECT sum(p.amount_paise) FROM payments p
  WHERE p.society_id = i.society_id AND p.invoice_id = i.id AND p.status IN ('pending','claimed')), 0)`;

@Injectable()
export class BillingService {
  constructor(
    private readonly tenantDb: TenantDatabaseService,
    @Optional() private readonly notifications?: NotificationsService,
  ) {}

  // ---------- Charge heads ----------

  async listChargeHeads(ctx: TenantContext) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can view charge settings');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT id AS "chargeHeadId", name, calculation_method AS "calculationMethod",
                default_amount_paise::bigint AS "defaultAmountPaise", is_active AS "isActive"
         FROM charge_heads WHERE society_id = $1 ORDER BY is_active DESC, name`,
        [ctx.societyId],
      );
      return { items: result.rows.map((r) => ({ ...r, defaultAmountPaise: Number(r.defaultAmountPaise) })) };
    });
  }

  async createChargeHead(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can change charges');
    const name = requiredText(body.name, 'Charge name', 120);
    const calculationMethod = oneOf(body.calculationMethod, CALCULATION_METHODS, 'calculationMethod', 'fixed');
    const amount = nonNegativePaise(body.defaultAmountPaise, 'defaultAmountPaise');
    try {
      return await this.tenantDb.withSociety(ctx.societyId, async (client) => {
        const result = await client.query(
          `INSERT INTO charge_heads (society_id, name, calculation_method, default_amount_paise)
           VALUES ($1,$2,$3,$4)
           RETURNING id AS "chargeHeadId", name, calculation_method AS "calculationMethod", is_active AS "isActive"`,
          [ctx.societyId, name, calculationMethod, amount],
        );
        await writeAudit(client, ctx.societyId, ctx.membership.userId, 'charge_head.created', 'charge_head', result.rows[0].chargeHeadId, { calculationMethod, amount });
        return { ...result.rows[0], defaultAmountPaise: amount };
      });
    } catch (error: any) {
      if (error?.code === '23505') throw new ConflictException('A charge with this name already exists');
      throw error;
    }
  }

  /** Switch a charge on/off and/or change its amount. A new amount applies to bills created from now on. */
  async setChargeHeadActive(ctx: TenantContext, chargeHeadId: string, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can change charges');
    assertUuid(chargeHeadId, 'chargeHeadId');
    const hasActive = body.isActive !== undefined;
    const hasAmount = body.defaultAmountPaise !== undefined;
    if (!hasActive && !hasAmount) throw new BadRequestException('Nothing to change');
    if (hasActive && typeof body.isActive !== 'boolean') throw new BadRequestException('isActive must be true or false');
    const amount = hasAmount ? nonNegativePaise(body.defaultAmountPaise, 'defaultAmountPaise') : null;
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const before = await client.query(
        `SELECT default_amount_paise::bigint AS amount FROM charge_heads WHERE society_id = $1 AND id = $2`,
        [ctx.societyId, chargeHeadId],
      );
      if (!before.rowCount) throw new NotFoundException('Charge not found');
      const result = await client.query(
        `UPDATE charge_heads SET is_active = COALESCE($3, is_active), default_amount_paise = COALESCE($4, default_amount_paise)
         WHERE society_id = $1 AND id = $2
         RETURNING id AS "chargeHeadId", is_active AS "isActive", default_amount_paise::bigint AS "defaultAmountPaise"`,
        [ctx.societyId, chargeHeadId, hasActive ? body.isActive : null, amount],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'charge_head.updated', 'charge_head', chargeHeadId, {
        ...(hasActive ? { isActive: body.isActive } : {}),
        ...(hasAmount ? { oldAmount: Number(before.rows[0].amount), newAmount: amount } : {}),
      });
      return { ...result.rows[0], defaultAmountPaise: Number(result.rows[0].defaultAmountPaise) };
    });
  }

  // ---------- Society UPI ----------

  async getUpiSettings(ctx: TenantContext) {
    requireRole(ctx, MANAGEMENT_ROLES, 'Only the society office can view payment settings');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT upi_id AS "upiId", COALESCE(upi_payee_name, name) AS "payeeName" FROM societies WHERE id = $1`,
        [ctx.societyId],
      );
      return result.rows[0] ?? { upiId: null, payeeName: null };
    });
  }

  async setUpiSettings(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can change the UPI ID');
    const upiId = requiredText(body.upiId, 'UPI ID', 256).replace(/\s+/g, '');
    if (!UPI_ID_RE.test(upiId)) throw new BadRequestException('Enter a valid UPI ID, for example greenpark@sbi');
    const payeeName = requiredText(body.payeeName, 'Account holder name', 100);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE societies SET upi_id = $2, upi_payee_name = $3 WHERE id = $1
         RETURNING upi_id AS "upiId", upi_payee_name AS "payeeName"`,
        [ctx.societyId, upiId, payeeName],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'society.upi_updated', 'society', ctx.societyId, { upiId });
      return result.rows[0];
    });
  }

  /** The UPI link a resident opens to pay a bill's remaining balance directly to the society. */
  async upiPaymentLink(ctx: TenantContext, invoiceId: string) {
    assertUuid(invoiceId, 'invoiceId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const invoice = await this.loadVisibleInvoice(client, ctx, invoiceId);
      if (invoice.status === 'void') throw new ConflictException('This bill was cancelled');
      if (invoice.balancePaise <= 0) throw new ConflictException('This bill is already fully paid');
      if (invoice.payablePaise <= 0) throw new ConflictException('Your payment for this bill is already submitted. The office will verify it soon.');
      const society = await client.query(
        `SELECT upi_id AS "upiId", COALESCE(upi_payee_name, name) AS "payeeName" FROM societies WHERE id = $1`,
        [ctx.societyId],
      );
      const { upiId, payeeName } = society.rows[0] ?? {};
      if (!upiId) throw new ConflictException('The society has not added its UPI ID yet. Please contact the office.');
      const note = `Maint ${invoice.invoiceNumber}`;
      return {
        upiUri: buildUpiUri({ upiId, payeeName, amountPaise: invoice.payablePaise, note }),
        upiId, payeeName, amountPaise: invoice.payablePaise, invoiceNumber: invoice.invoiceNumber, note,
      };
    });
  }

  // ---------- Invoices ----------

  /**
   * Creates one invoice per active flat for the month. Safe to run again:
   * a flat that already has an invoice for that month is skipped, never billed twice.
   */
  async generateInvoices(ctx: TenantContext, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can generate bills');
    const { periodDate, compact } = parsePeriod(body.billingPeriod);
    const dueDate = isoDate(body.dueDate, 'dueDate');
    if (dueDate < periodDate) throw new BadRequestException('Due date cannot be before the billing month');
    const generated = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const heads = await client.query(
        `SELECT id, name, calculation_method AS "calculationMethod", default_amount_paise AS "defaultAmountPaise"
         FROM charge_heads WHERE society_id = $1 AND is_active = true AND calculation_method IN ('fixed','per_sqft') ORDER BY name`,
        [ctx.societyId],
      );
      if (!heads.rowCount) throw new BadRequestException('Add at least one active charge (for example Maintenance) before generating bills');
      const units = await client.query(
        `SELECT id, unit_number AS "unitNumber", area_sqft AS "areaSqft" FROM units
         WHERE society_id = $1 AND status = 'active' ORDER BY unit_number`,
        [ctx.societyId],
      );
      const summary = { created: 0, alreadyBilled: 0, skippedMissingArea: [] as string[], skippedZero: [] as string[], totalPaise: 0 };
      const billedUnitIds: string[] = [];
      for (const unit of units.rows as BillableUnit[]) {
        const { items, missingArea } = calculateInvoiceItems(unit, heads.rows as ChargeHead[]);
        if (missingArea) { summary.skippedMissingArea.push(unit.unitNumber); continue; }
        const total = items.reduce((sum, item) => sum + item.amountPaise, 0);
        if (total <= 0) { summary.skippedZero.push(unit.unitNumber); continue; }
        // A month whose bill was cancelled can be billed again; the new bill gets its own number (…-R2).
        const earlier = await client.query(
          `SELECT count(*)::int AS total, count(*) FILTER (WHERE status <> 'void')::int AS live
           FROM invoices WHERE society_id = $1 AND unit_id = $2 AND billing_period = $3`,
          [ctx.societyId, unit.id, periodDate],
        );
        const prev = (earlier.rows[0] ?? { total: 0, live: 0 }) as { total: number; live: number };
        if (prev.live > 0) { summary.alreadyBilled += 1; continue; }
        const base = `${compact}-${unit.unitNumber}`;
        const invoiceNumber = (prev.total > 0 ? `${base}-R${prev.total + 1}` : base).slice(0, 60);
        const inserted = await client.query(
          `INSERT INTO invoices (society_id, unit_id, invoice_number, billing_period, due_date, subtotal_paise, total_paise, status)
           VALUES ($1,$2,$3,$4,$5,$6,$6,'issued')
           ON CONFLICT (society_id, unit_id, billing_period) WHERE status <> 'void' DO NOTHING
           RETURNING id`,
          [ctx.societyId, unit.id, invoiceNumber, periodDate, dueDate, total],
        );
        // Until the database update (migration 008) is applied, a cancelled bill still blocks the month.
        if (!inserted.rowCount) { summary.alreadyBilled += 1; continue; }
        const invoiceId = inserted.rows[0].id as string;
        for (const item of items) {
          await client.query(
            `INSERT INTO invoice_items (society_id, invoice_id, charge_head_id, description, quantity, unit_amount_paise, amount_paise)
             VALUES ($1,$2,$3,$4,$5,$6,$7)`,
            [ctx.societyId, invoiceId, item.chargeHeadId, item.description.slice(0, 180), item.quantity, item.unitAmountPaise, item.amountPaise],
          );
        }
        await client.query(
          `INSERT INTO ledger_entries (society_id, unit_id, entry_type, amount_paise, description, created_by)
           VALUES ($1,$2,'debit',$3,$4,$5)`,
          [ctx.societyId, unit.id, total, `Invoice ${invoiceNumber}`, ctx.membership.userId],
        );
        summary.created += 1;
        summary.totalPaise += total;
        billedUnitIds.push(unit.id);
      }
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'invoices.generated', 'invoice', null, {
        billingPeriod: periodDate, created: summary.created, alreadyBilled: summary.alreadyBilled,
      });
      return { summary, billedUnitIds };
    });
    if (generated.billedUnitIds.length > 0) {
      // Only the flats that actually got a bill (this includes a Society Admin who lives in one of them).
      void this.notifications?.notify(ctx.societyId, { kind: 'units', unitIds: generated.billedUnitIds }, {
        title: 'New maintenance bill', body: `Your bill for ${body.billingPeriod} is ready. Due date: ${dueDate}`, data: { type: 'invoice' },
      });
    }
    return generated.summary;
  }

  async listInvoices(ctx: TenantContext, query: { period?: string; status?: string; mine?: string; page?: string; pageSize?: string }) {
    const { page, pageSize, offset } = pagination(query.page, query.pageSize, 50);
    const period = query.period ? parsePeriod(query.period).periodDate : null;
    const status = query.status ? oneOf(query.status, ['issued', 'part_paid', 'paid', 'overdue', 'void'] as const, 'status') : null;
    // mine=true: only my own flat's bills, even for the society office.
    const everyone = isManagement(ctx) && query.mine !== 'true';
    if (!everyone && !ctx.membership.unitId) return { items: [], page, pageSize };
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT * FROM (
           SELECT i.id AS "invoiceId", i.invoice_number AS "invoiceNumber", i.billing_period AS "billingPeriod",
                  i.issue_date AS "issueDate", i.due_date AS "dueDate", i.total_paise::bigint AS "totalPaise",
                  ${PAID_SUBQUERY}::bigint AS "paidPaise", ${CLAIMED_SUBQUERY}::bigint AS "claimedPaise", ${EFFECTIVE_STATUS} AS status,
                  i.unit_id AS "unitId", u.unit_number AS "unitNumber"
           FROM invoices i JOIN units u ON u.id = i.unit_id AND u.society_id = i.society_id
           WHERE i.society_id = $1 AND ($2::boolean OR i.unit_id = $3::uuid) AND ($4::date IS NULL OR i.billing_period = $4::date)
         ) x
         WHERE ($5::text IS NULL OR x.status = $5)
         ORDER BY x."billingPeriod" DESC, x."unitNumber"
         LIMIT $6 OFFSET $7`,
        [ctx.societyId, everyone, ctx.membership.unitId, period, status, pageSize, offset],
      );
      return { items: result.rows.map(toInvoiceAmounts), page, pageSize };
    });
  }

  async getInvoice(ctx: TenantContext, invoiceId: string) {
    assertUuid(invoiceId, 'invoiceId');
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const invoice = await this.loadVisibleInvoice(client, ctx, invoiceId);
      const items = await client.query(
        `SELECT description, quantity, unit_amount_paise::bigint AS "unitAmountPaise", amount_paise::bigint AS "amountPaise"
         FROM invoice_items WHERE society_id = $1 AND invoice_id = $2 ORDER BY description`,
        [ctx.societyId, invoiceId],
      );
      const payments = await client.query(
        `SELECT id AS "paymentId", amount_paise::bigint AS "amountPaise", method, status, utr_reference AS "utrReference",
                received_at AS "receivedAt", created_at AS "createdAt"
         FROM payments WHERE society_id = $1 AND invoice_id = $2 ORDER BY created_at`,
        [ctx.societyId, invoiceId],
      );
      return {
        ...invoice,
        items: items.rows.map((r) => ({ ...r, quantity: Number(r.quantity), unitAmountPaise: Number(r.unitAmountPaise), amountPaise: Number(r.amountPaise) })),
        payments: payments.rows.map((r) => ({ ...r, amountPaise: Number(r.amountPaise) })),
      };
    });
  }

  /** Cancels a wrong bill. Allowed only before any payment is verified; the ledger gets a reversal, nothing is deleted. */
  async voidInvoice(ctx: TenantContext, invoiceId: string, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can cancel bills');
    assertUuid(invoiceId, 'invoiceId');
    const reason = requiredText(body.reason, 'Reason', 300);
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const found = await client.query(
        `SELECT id, status, unit_id AS "unitId", invoice_number AS "invoiceNumber", total_paise AS "totalPaise"
         FROM invoices WHERE society_id = $1 AND id = $2 FOR UPDATE`,
        [ctx.societyId, invoiceId],
      );
      const invoice = found.rows[0];
      if (!invoice) throw new NotFoundException('Invoice not found');
      if (invoice.status === 'void') throw new ConflictException('Invoice is already cancelled');
      const paid = await client.query(
        `SELECT 1 FROM payments WHERE society_id = $1 AND invoice_id = $2 AND status IN ('verified','claimed','pending') LIMIT 1`,
        [ctx.societyId, invoiceId],
      );
      if (paid.rowCount) throw new ConflictException('This bill has payments. Reject or refund them before cancelling.');
      await client.query(`UPDATE invoices SET status = 'void' WHERE society_id = $1 AND id = $2`, [ctx.societyId, invoiceId]);
      const debit = await client.query(
        `SELECT id FROM ledger_entries WHERE society_id = $1 AND unit_id = $2 AND entry_type = 'debit' AND description = $3
         ORDER BY created_at DESC LIMIT 1`,
        [ctx.societyId, invoice.unitId, `Invoice ${invoice.invoiceNumber}`],
      );
      await client.query(
        `INSERT INTO ledger_entries (society_id, unit_id, entry_type, amount_paise, description, reverses_entry_id, created_by)
         VALUES ($1,$2,'reversal',$3,$4,$5,$6)`,
        [ctx.societyId, invoice.unitId, invoice.totalPaise, `Cancelled invoice ${invoice.invoiceNumber}: ${reason}`, debit.rows[0]?.id ?? null, ctx.membership.userId],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'invoice.voided', 'invoice', invoiceId, { reason });
      return { invoiceId, status: 'void' };
    });
  }

  // ---------- Payments ----------

  /**
   * A resident reports a payment (UPI/bank/cash). It stays "claimed" until the office verifies it,
   * because a client-side claim is never proof of money received.
   * A Society Admin recording cash in hand may verify in the same step.
   */
  async recordPayment(ctx: TenantContext, body: Record<string, unknown>) {
    const invoiceId = assertUuid(body.invoiceId, 'invoiceId');
    const amount = positivePaise(body.amountPaise, 'amountPaise');
    const method = oneOf(body.method, PAYMENT_METHODS, 'method');
    const utr = optionalText(body.utrReference, 'UTR / reference', 100);
    if ((method === 'upi' || method === 'bank_transfer') && !utr) throw new BadRequestException('UTR / transaction reference is required for UPI and bank transfers');
    if (method === 'upi' && utr && !UPI_UTR_RE.test(utr)) {
      throw new BadRequestException('Enter the 12-digit UTR / UPI reference number shown in your UPI app');
    }
    const idempotencyKey = requiredText(body.idempotencyKey, 'idempotencyKey', 160);
    const verifyNow = body.verifyNow === true;
    if (verifyNow && ctx.membership.role !== 'society_admin') throw new ForbiddenException('Only a Society Admin can verify payments');
    type Outcome = { result: Record<string, unknown>; claimed?: { unitNumber: string; invoiceNumber: string } };
    const outcome = await this.tenantDb.withSociety<Outcome>(ctx.societyId, async (client) => {
      const existing = await client.query(
        `SELECT id AS "paymentId", status, amount_paise::bigint AS "amountPaise" FROM payments WHERE society_id = $1 AND idempotency_key = $2`,
        [ctx.societyId, idempotencyKey],
      );
      if (existing.rowCount) return { result: { ...existing.rows[0], amountPaise: Number(existing.rows[0].amountPaise), duplicate: true } };

      const invoice = await this.loadVisibleInvoice(client, ctx, invoiceId, true);
      if (invoice.status === 'void') throw new ConflictException('This bill was cancelled');
      if (utr) {
        // One bank transfer can only pay once: stops the same UTR being submitted twice.
        const reused = await client.query(
          `SELECT 1 FROM payments WHERE society_id = $1 AND utr_reference = $2 AND status IN ('pending','claimed','verified') LIMIT 1`,
          [ctx.societyId, utr],
        );
        if (reused.rowCount) throw new ConflictException('This UTR / reference number has already been submitted');
      }
      if (invoice.balancePaise <= 0) throw new ConflictException('This bill is already fully paid');
      // Payments already reported and waiting for the office count too, so the same bill is not paid twice.
      const balance = invoice.payablePaise;
      if (balance <= 0) throw new ConflictException('A payment for this bill is already waiting for the office to verify it');
      if (amount > balance) {
        throw new BadRequestException(invoice.claimedPaise > 0
          ? `Amount is more than what is left to pay (₹${(balance / 100).toFixed(2)}); ₹${(invoice.claimedPaise / 100).toFixed(2)} is already waiting for verification`
          : `Amount is more than the balance due (₹${(balance / 100).toFixed(2)})`);
      }

      const result = await client.query(
        `INSERT INTO payments (society_id, invoice_id, amount_paise, method, status, utr_reference, idempotency_key)
         VALUES ($1,$2,$3,$4,'claimed',$5,$6)
         RETURNING id AS "paymentId", status, amount_paise::bigint AS "amountPaise"`,
        [ctx.societyId, invoiceId, amount, method, utr, idempotencyKey],
      );
      const payment = { ...result.rows[0], amountPaise: Number(result.rows[0].amountPaise) };
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'payment.claimed', 'payment', payment.paymentId, { invoiceId, amount, method });
      if (verifyNow) return { result: await this.applyVerification(client, ctx.societyId, ctx.membership.userId, payment.paymentId) };
      return { result: payment, claimed: { unitNumber: invoice.unitNumber as string, invoiceNumber: invoice.invoiceNumber as string } };
    });
    if (outcome.claimed) {
      // Tell the office a payment is waiting to be checked against the bank statement.
      void this.notifications?.notify(ctx.societyId, { kind: 'roles', roles: ['society_admin'] }, {
        title: 'Payment to verify',
        body: `${outcome.claimed.unitNumber}: ₹${(amount / 100).toFixed(2)} by ${method.toUpperCase()}${utr ? ` (UTR ${utr})` : ''}. Check the bank and verify.`,
        data: { type: 'payment' },
      }, ctx.membership.userId);
    }
    return outcome.result;
  }

  async listPayments(ctx: TenantContext, query: { status?: string; from?: string; to?: string; page?: string; pageSize?: string }) {
    const { page, pageSize, offset } = pagination(query.page, query.pageSize, 50);
    const status = query.status ? oneOf(query.status, ['pending', 'claimed', 'verified', 'failed', 'refunded'] as const, 'status') : null;
    const from = query.from ? isoDate(query.from, 'from') : null;
    const to = query.to ? isoDate(query.to, 'to') : null;
    if (from && to && from > to) throw new BadRequestException('"from" date must be before "to" date');
    const everyone = isManagement(ctx);
    if (!everyone && !ctx.membership.unitId) return { items: [], page, pageSize };
    return this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `SELECT p.id AS "paymentId", p.amount_paise::bigint AS "amountPaise", p.method, p.status, p.utr_reference AS "utrReference",
                p.received_at AS "receivedAt", p.created_at AS "createdAt", i.id AS "invoiceId", i.invoice_number AS "invoiceNumber",
                u.unit_number AS "unitNumber"
         FROM payments p
         JOIN invoices i ON i.id = p.invoice_id AND i.society_id = p.society_id
         JOIN units u ON u.id = i.unit_id AND u.society_id = i.society_id
         WHERE p.society_id = $1 AND ($2::boolean OR i.unit_id = $3::uuid) AND ($4::text IS NULL OR p.status = $4)
           AND ($5::date IS NULL OR (COALESCE(p.received_at, p.created_at) AT TIME ZONE 'Asia/Kolkata')::date >= $5::date)
           AND ($6::date IS NULL OR (COALESCE(p.received_at, p.created_at) AT TIME ZONE 'Asia/Kolkata')::date <= $6::date)
         ORDER BY CASE p.status WHEN 'claimed' THEN 0 WHEN 'pending' THEN 1 ELSE 2 END, p.created_at DESC
         LIMIT $7 OFFSET $8`,
        [ctx.societyId, everyone, ctx.membership.unitId, status, from, to, pageSize, offset],
      );
      return { items: result.rows.map((r) => ({ ...r, amountPaise: Number(r.amountPaise) })), page, pageSize };
    });
  }

  async verifyPayment(ctx: TenantContext, paymentId: string) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can verify payments');
    assertUuid(paymentId, 'paymentId');
    const verified = await this.tenantDb.withSociety(ctx.societyId, (client) => this.applyVerification(client, ctx.societyId, ctx.membership.userId, paymentId));
    this.paymentReceived(ctx.societyId, verified);
    return verified;
  }

  /** Tells the flat its payment was accepted. */
  paymentReceived(societyId: string, verified: { unitId: string; amountPaise: number; invoiceStatus: string }) {
    void this.notifications?.notify(societyId, { kind: 'unit', unitId: verified.unitId }, {
      title: 'Payment received ✅',
      body: `₹${(verified.amountPaise / 100).toFixed(2)} received${verified.invoiceStatus === 'paid' ? '. Bill fully paid.' : ''}`,
      data: { type: 'invoice' },
    });
  }

  async rejectPayment(ctx: TenantContext, paymentId: string, body: Record<string, unknown>) {
    requireRole(ctx, ADMIN_ONLY, 'Only a Society Admin can reject payments');
    assertUuid(paymentId, 'paymentId');
    const reason = requiredText(body.reason, 'Reason', 300);
    const rejected =await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `UPDATE payments p SET status = 'failed'
         FROM invoices i
         WHERE p.society_id = $1 AND p.id = $2 AND p.status IN ('pending','claimed')
           AND i.society_id = p.society_id AND i.id = p.invoice_id
         RETURNING p.id AS "paymentId", p.status, p.amount_paise::bigint AS "amountPaise", i.unit_id AS "unitId"`,
        [ctx.societyId, paymentId],
      );
      if (!result.rowCount) throw new NotFoundException('Payment not found or already processed');
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'payment.rejected', 'payment', paymentId, { reason });
      return result.rows[0] as { paymentId: string; status: string; amountPaise: string; unitId: string };
    });
    // The flat must know, otherwise they believe the bill is paid.
    void this.notifications?.notify(ctx.societyId, { kind: 'unit', unitId: rejected.unitId }, {
      title: 'Payment not accepted ❌',
      body: `Your payment of ₹${(Number(rejected.amountPaise) / 100).toFixed(2)} could not be verified. Reason: ${reason}`,
      data: { type: 'invoice' },
    });
    return { paymentId: rejected.paymentId, status: rejected.status };
  }

  /**
   * Marks a payment verified, credits the ledger and updates the bill.
   * actorUserId is null when the payment gateway's signed webhook is the verifier.
   * allowOverpay is only for gateway money that has already been captured: refusing it would
   * not return the money, so it is recorded and flagged in the audit log instead.
   */
  async applyVerification(client: PoolClient, societyId: string, actorUserId: string | null, paymentId: string, allowOverpay = false) {
    const found = await client.query(
      `SELECT p.id, p.status, p.amount_paise AS "amountPaise", p.invoice_id AS "invoiceId", i.unit_id AS "unitId",
              i.total_paise AS "totalPaise", i.invoice_number AS "invoiceNumber", i.status AS "invoiceStatus"
       FROM payments p JOIN invoices i ON i.id = p.invoice_id AND i.society_id = p.society_id
       WHERE p.society_id = $1 AND p.id = $2
       FOR UPDATE OF p, i`,
      [societyId, paymentId],
    );
    const payment = found.rows[0];
    if (!payment) throw new NotFoundException('Payment not found');
    if (payment.status === 'verified') throw new ConflictException('Payment is already verified');
    if (payment.status !== 'claimed' && payment.status !== 'pending') throw new ConflictException(`Payment is ${payment.status}`);
    if (payment.invoiceStatus === 'void' && !allowOverpay) throw new ConflictException('The bill for this payment was cancelled');
    const alreadyPaid = await client.query(
      `SELECT COALESCE(sum(amount_paise),0)::bigint AS paid FROM payments WHERE society_id = $1 AND invoice_id = $2 AND status = 'verified'`,
      [societyId, payment.invoiceId],
    );
    const paidBefore = Number(alreadyPaid.rows[0].paid);
    const amount = Number(payment.amountPaise);
    const total = Number(payment.totalPaise);
    const overpaid = paidBefore + amount > total;
    if (overpaid && !allowOverpay) throw new ConflictException('Verifying this payment would exceed the bill amount');

    await client.query(
      `UPDATE payments SET status = 'verified', verified_by = $3, received_at = COALESCE(received_at, now())
       WHERE society_id = $1 AND id = $2`,
      [societyId, paymentId, actorUserId],
    );
    await client.query(
      `INSERT INTO ledger_entries (society_id, unit_id, payment_id, entry_type, amount_paise, description, created_by)
       VALUES ($1,$2,$3,'credit',$4,$5,$6)`,
      [societyId, payment.unitId, paymentId, amount, `Payment for invoice ${payment.invoiceNumber}`, actorUserId],
    );
    const newStatus = payment.invoiceStatus === 'void' ? 'void' : paidBefore + amount >= total ? 'paid' : 'part_paid';
    await client.query(`UPDATE invoices SET status = $3 WHERE society_id = $1 AND id = $2`, [societyId, payment.invoiceId, newStatus]);
    await writeAudit(client, societyId, actorUserId, 'payment.verified', 'payment', paymentId, {
      amount, invoiceStatus: newStatus, ...(overpaid ? { overpaid: true } : {}), ...(actorUserId ? {} : { verifiedBy: 'gateway' }),
    });
    return { paymentId, status: 'verified', amountPaise: amount, invoiceStatus: newStatus, unitId: payment.unitId as string };
  }

  async loadVisibleInvoice(client: PoolClient, ctx: TenantContext, invoiceId: string, lock = false) {
    const result = await client.query(
      `SELECT i.id AS "invoiceId", i.invoice_number AS "invoiceNumber", i.billing_period AS "billingPeriod",
              i.issue_date AS "issueDate", i.due_date AS "dueDate", i.total_paise::bigint AS "totalPaise",
              ${PAID_SUBQUERY}::bigint AS "paidPaise", ${CLAIMED_SUBQUERY}::bigint AS "claimedPaise", ${EFFECTIVE_STATUS} AS status,
              i.unit_id AS "unitId", u.unit_number AS "unitNumber"
       FROM invoices i JOIN units u ON u.id = i.unit_id AND u.society_id = i.society_id
       WHERE i.society_id = $1 AND i.id = $2 ${lock ? 'FOR UPDATE OF i' : ''}`,
      [ctx.societyId, invoiceId],
    );
    const row = result.rows[0];
    if (!row) throw new NotFoundException('Invoice not found');
    if (!isManagement(ctx) && row.unitId !== ctx.membership.unitId) throw new NotFoundException('Invoice not found');
    return toInvoiceAmounts(row);
  }
}

function toInvoiceAmounts<T extends Record<string, any>>(row: T) {
  const totalPaise = Number(row.totalPaise);
  const paidPaise = Number(row.paidPaise);
  const claimedPaise = Number(row.claimedPaise ?? 0);
  const balancePaise = Math.max(totalPaise - paidPaise, 0);
  // What can still be paid: the balance minus payments already reported and waiting for the office.
  return { ...row, totalPaise, paidPaise, claimedPaise, balancePaise, payablePaise: Math.max(balancePaise - claimedPaise, 0) };
}

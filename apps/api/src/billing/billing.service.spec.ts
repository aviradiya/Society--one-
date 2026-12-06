import { BadRequestException, ConflictException, ForbiddenException, NotFoundException } from '@nestjs/common';
import { BillingService, calculateInvoiceItems, parsePeriod } from './billing.service';
import { ExpensesService, defaultRange } from './expenses.service';
import { OTHER_UNIT_ID, ROW_ID, SOCIETY_ID, UNIT_ID, USER_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

const invoiceRow = (overrides: Record<string, unknown> = {}) => ({
  invoiceId: ROW_ID, invoiceNumber: '202612-A-101', totalPaise: '150000', paidPaise: '0', status: 'issued', unitId: UNIT_ID, ...overrides,
});

describe('calculateInvoiceItems', () => {
  const heads = [
    { id: 'h1', name: 'Maintenance', calculationMethod: 'fixed', defaultAmountPaise: '150000' },
    { id: 'h2', name: 'Sinking fund', calculationMethod: 'per_sqft', defaultAmountPaise: 150 },
  ];
  it('adds fixed and per-sq.ft. charges in paise', () => {
    const { items, missingArea } = calculateInvoiceItems({ id: 'u', unitNumber: 'A-101', areaSqft: '850.50' }, heads);
    expect(missingArea).toBe(false);
    expect(items.map((i) => i.amountPaise)).toEqual([150000, 127575]);
  });
  it('flags a flat without area when a per-sq.ft. charge exists', () => {
    expect(calculateInvoiceItems({ id: 'u', unitNumber: 'A-102', areaSqft: null }, heads).missingArea).toBe(true);
  });
});

describe('parsePeriod', () => {
  it('accepts YYYY-MM only', () => {
    expect(parsePeriod('2026-12')).toEqual({ periodDate: '2026-12-01', compact: '202612' });
    expect(() => parsePeriod('2026-13')).toThrow(BadRequestException);
    expect(() => parsePeriod('Dec 2026')).toThrow(BadRequestException);
  });
});

describe('BillingService', () => {
  it('only lets a Society Admin generate bills', async () => {
    const { db } = fakeDb();
    await expect(new BillingService(db).generateInvoices(ctx('committee_member'), { billingPeriod: '2026-12', dueDate: '2026-12-10' }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('generates bills once and skips flats already billed', async () => {
    const { db, calls } = fakeDb([
      [/FROM charge_heads/, { rows: [{ id: 'h1', name: 'Maintenance', calculationMethod: 'fixed', defaultAmountPaise: '150000' }] }],
      [/FROM units/, { rows: [{ id: UNIT_ID, unitNumber: 'A-101', areaSqft: null }, { id: OTHER_UNIT_ID, unitNumber: 'A-102', areaSqft: null }] }],
      [/INSERT INTO invoices/, (_sql, params) => (params[1] === UNIT_ID ? { rows: [{ id: ROW_ID }] } : { rows: [] })],
    ]);
    const result = await new BillingService(db).generateInvoices(ctx('society_admin', null), { billingPeriod: '2026-12', dueDate: '2026-12-10' });
    expect(result).toMatchObject({ created: 1, alreadyBilled: 1, totalPaise: 150000 });
    expect(calls.filter((c) => c.sql.includes("'debit'"))).toHaveLength(1);
    expect(calls.find((c) => c.sql.includes('INSERT INTO invoices'))!.sql).toContain('ON CONFLICT');
  });

  it('refuses to generate bills without any charge', async () => {
    const { db } = fakeDb();
    await expect(new BillingService(db).generateInvoices(ctx('society_admin', null), { billingPeriod: '2026-12', dueDate: '2026-12-10' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('keeps a resident claim as "claimed" until the office verifies it', async () => {
    const { db, calls } = fakeDb([
      [/FROM invoices i/, { rows: [invoiceRow()] }],
      [/INSERT INTO payments/, { rows: [{ paymentId: ROW_ID, status: 'claimed', amountPaise: '150000' }] }],
    ]);
    const result = await new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 150000, method: 'upi', utrReference: '412345678901', idempotencyKey: 'k1',
    });
    expect(result.status).toBe('claimed');
    expect(calls.some((c) => c.sql.includes("status = 'verified'") && c.sql.startsWith('UPDATE'))).toBe(false);
  });

  it('requires a UTR for UPI payments', async () => {
    const { db } = fakeDb();
    await expect(new BillingService(db).recordPayment(ctx('resident'), { invoiceId: ROW_ID, amountPaise: 100, method: 'upi', idempotencyKey: 'k' }))
      .rejects.toBeInstanceOf(BadRequestException);
  });

  it('does not let a resident pay or see another flat\'s bill', async () => {
    const { db } = fakeDb([[/FROM invoices i/, { rows: [invoiceRow({ unitId: OTHER_UNIT_ID })] }]]);
    await expect(new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 100, method: 'cash', idempotencyKey: 'k2',
    })).rejects.toBeInstanceOf(NotFoundException);
  });

  it('rejects paying more than the balance', async () => {
    const { db } = fakeDb([[/FROM invoices i/, { rows: [invoiceRow({ paidPaise: '100000' })] }]]);
    await expect(new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 60000, method: 'cash', idempotencyKey: 'k3',
    })).rejects.toBeInstanceOf(BadRequestException);
  });

  it('bills a month again after its bill was cancelled, with a new bill number', async () => {
    const { db, calls } = fakeDb([
      [/FROM charge_heads/, { rows: [{ id: 'h1', name: 'Maintenance', calculationMethod: 'fixed', defaultAmountPaise: 150000 }] }],
      [/FROM units/, { rows: [{ id: UNIT_ID, unitNumber: 'A-101', areaSqft: null }] }],
      [/count\(\*\) FILTER/, { rows: [{ total: 1, live: 0 }] }],
      [/INSERT INTO invoices/, { rows: [{ id: ROW_ID }] }],
    ]);
    const result = await new BillingService(db).generateInvoices(ctx('society_admin', null), { billingPeriod: '2026-12', dueDate: '2026-12-10' });
    expect(result).toMatchObject({ created: 1, alreadyBilled: 0 });
    const insert = calls.find((c) => c.sql.includes('INSERT INTO invoices'))!;
    expect(insert.params[2]).toBe('202612-A-101-R2');
    expect(insert.sql).toContain("WHERE status <> 'void'");
  });

  it('changes a charge amount and records the old one', async () => {
    const { db, calls } = fakeDb([
      [/SELECT default_amount_paise/, { rows: [{ amount: '150000' }] }],
      [/UPDATE charge_heads/, { rows: [{ chargeHeadId: ROW_ID, isActive: true, defaultAmountPaise: '200000' }] }],
    ]);
    const result = await new BillingService(db).setChargeHeadActive(ctx('society_admin', null), ROW_ID, { defaultAmountPaise: 200000 });
    expect(result).toMatchObject({ defaultAmountPaise: 200000, isActive: true });
    const audit = calls.find((c) => c.sql.includes('audit_logs'))!;
    expect(JSON.stringify(audit.params)).toContain('150000');
  });

  it('does not accept a second claim while the first is waiting for verification', async () => {
    const { db, calls } = fakeDb([[/FROM invoices i/, { rows: [invoiceRow({ claimedPaise: '150000' })] }]]);
    await expect(new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 150000, method: 'upi', utrReference: '412345678902', idempotencyKey: 'k4',
    })).rejects.toBeInstanceOf(ConflictException);
    expect(calls.some((c) => c.sql.includes('INSERT INTO payments'))).toBe(false);
  });

  it('shows what is still payable after a claim', async () => {
    const { db } = fakeDb([[/FROM invoices i/, { rows: [invoiceRow({ claimedPaise: '50000' })] }]]);
    const invoice = await new BillingService(db).getInvoice(ctx('resident'), ROW_ID);
    expect(invoice).toMatchObject({ balancePaise: 150000, claimedPaise: 50000, payablePaise: 100000 });
  });

  it('returns the earlier payment when the same idempotency key is reused', async () => {
    const { db, calls } = fakeDb([[/idempotency_key = \$2/, { rows: [{ paymentId: ROW_ID, status: 'claimed', amountPaise: '500' }] }]]);
    const result = await new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 500, method: 'cash', idempotencyKey: 'same',
    });
    expect(result).toMatchObject({ duplicate: true, amountPaise: 500 });
    expect(calls.some((c) => c.sql.includes('INSERT INTO payments'))).toBe(false);
  });

  it('verifies a payment, credits the ledger and marks the bill paid', async () => {
    const { db, calls } = fakeDb([
      [/FOR UPDATE OF p, i/, { rows: [{ id: ROW_ID, status: 'claimed', amountPaise: '150000', invoiceId: ROW_ID, unitId: UNIT_ID, totalPaise: '150000', invoiceNumber: 'X', invoiceStatus: 'issued' }] }],
      [/AS paid FROM payments/, { rows: [{ paid: '0' }] }],
    ]);
    const result = await new BillingService(db).verifyPayment(ctx('society_admin', null), ROW_ID);
    expect(result).toMatchObject({ status: 'verified', invoiceStatus: 'paid' });
    const credit = calls.find((c) => c.sql.includes("'credit'"))!;
    expect(credit.params).toEqual([SOCIETY_ID, UNIT_ID, ROW_ID, 150000, 'Payment for invoice X', USER_ID]);
  });

  it('will not verify the same payment twice', async () => {
    const { db } = fakeDb([[/FOR UPDATE OF p, i/, { rows: [{ id: ROW_ID, status: 'verified' }] }]]);
    await expect(new BillingService(db).verifyPayment(ctx('society_admin', null), ROW_ID)).rejects.toBeInstanceOf(ConflictException);
  });

  it('does not let a committee member verify money', async () => {
    const { db } = fakeDb();
    await expect(new BillingService(db).verifyPayment(ctx('committee_member'), ROW_ID)).rejects.toBeInstanceOf(ForbiddenException);
  });
});

describe('ExpensesService', () => {
  it('uses the Indian financial year by default', () => {
    expect(defaultRange(new Date('2026-12-04T00:00:00Z'))).toEqual({ from: '2026-04-01', to: '2027-03-31' });
    expect(defaultRange(new Date('2027-02-01T00:00:00Z'))).toEqual({ from: '2026-04-01', to: '2027-03-31' });
  });

  it('keeps expenses away from residents', async () => {
    const { db } = fakeDb();
    await expect(new ExpensesService(db).list(ctx('resident'), {})).rejects.toBeInstanceOf(ForbiddenException);
    await expect(new ExpensesService(db).summary(ctx('guard', null), {})).rejects.toBeInstanceOf(ForbiddenException);
  });

  it('rejects a future-dated expense', async () => {
    const { db } = fakeDb();
    await expect(new ExpensesService(db).create(ctx('society_admin', null), {
      category: 'Electricity', description: 'Common light bill', amountPaise: 500000, expenseDate: '2999-01-01',
    })).rejects.toBeInstanceOf(BadRequestException);
  });

  it('cancels a wrong expense and keeps it out of the list', async () => {
    const { db, calls } = fakeDb([
      [/information_schema/, { rows: [{ '?column?': 1 }], rowCount: 1 }],
      [/UPDATE expenses SET cancelled_at/, { rows: [{ expenseId: ROW_ID, amountPaise: '5000000', category: 'Repairs' }], rowCount: 1 }],
    ]);
    const service = new ExpensesService(db);
    await expect(service.cancel(ctx('society_admin', null), ROW_ID, { reason: 'Typed 50000 instead of 5000' }))
      .resolves.toEqual({ expenseId: ROW_ID, cancelled: true });
    await service.list(ctx('society_admin', null), {});
    expect(calls.find((c) => c.sql.includes('FROM expenses e'))!.sql).toContain('cancelled_at IS NULL');
  });

  it('explains when the database update for cancelling is not applied yet', async () => {
    const { db } = fakeDb();
    await expect(new ExpensesService(db).cancel(ctx('society_admin', null), ROW_ID, { reason: 'Duplicate' }))
      .rejects.toBeInstanceOf(ConflictException);
    await expect(new ExpensesService(db).cancel(ctx('committee_member', null), ROW_ID, { reason: 'Duplicate' }))
      .rejects.toBeInstanceOf(ForbiddenException);
  });

  it('computes net = collected - expenses', async () => {
    const { db } = fakeDb([
      [/FROM invoices\s+WHERE/, { rows: [{ total: '300000', count: 2 }] }],
      [/status = 'verified'\s+AND \(received_at/, { rows: [{ total: '150000', count: 1 }] }],
      [/status IN \('pending','claimed'\)/, { rows: [{ total: '0', count: 0 }] }],
      [/FROM expenses/, { rows: [{ category: 'Electricity', total: '50000' }] }],
      [/WHERE due > 0/, { rows: [{ total: '150000', units: 1 }] }],
    ]);
    const report = await new ExpensesService(db).summary(ctx('society_admin', null), { from: '2026-04-01', to: '2027-03-31' });
    expect(report).toMatchObject({ billedPaise: 300000, collectedPaise: 150000, expensePaise: 50000, netPaise: 100000, outstandingPaise: 150000 });
  });
});

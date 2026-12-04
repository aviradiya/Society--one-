import { BadRequestException, ConflictException, ForbiddenException } from '@nestjs/common';
import { BillingService, buildUpiUri } from './billing.service';
import { OTHER_UNIT_ID, ROW_ID, UNIT_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

const invoice = { invoiceId: ROW_ID, invoiceNumber: '202612-A-101', totalPaise: '150000', paidPaise: '0', status: 'issued', unitId: UNIT_ID };

describe('UPI payments', () => {
  it('builds a standard UPI link with the exact amount', () => {
    const uri = buildUpiUri({ upiId: 'greenpark@sbi', payeeName: 'Green Park Society', amountPaise: 150050, note: 'Maint 202612-A-101' });
    expect(uri).toBe('upi://pay?pa=greenpark%40sbi&pn=Green%20Park%20Society&am=1500.50&cu=INR&tn=Maint%20202612-A-101');
  });

  it('gives a resident the UPI link for their own bill balance', async () => {
    const { db } = fakeDb([
      [/FROM invoices i/, { rows: [{ ...invoice, paidPaise: '50000' }] }],
      [/FROM societies/, { rows: [{ upiId: 'greenpark@sbi', payeeName: 'Green Park' }] }],
    ]);
    const link = await new BillingService(db).upiPaymentLink(ctx('resident'), ROW_ID);
    expect(link).toMatchObject({ amountPaise: 100000, upiId: 'greenpark@sbi' });
    expect(link.upiUri).toContain('am=1000.00');
  });

  it('explains when the society has no UPI ID yet', async () => {
    const { db } = fakeDb([[/FROM invoices i/, { rows: [invoice] }], [/FROM societies/, { rows: [{ upiId: null, payeeName: 'X' }] }]]);
    await expect(new BillingService(db).upiPaymentLink(ctx('resident'), ROW_ID)).rejects.toBeInstanceOf(ConflictException);
  });

  it('never gives a link for another flat\'s bill', async () => {
    const { db } = fakeDb([[/FROM invoices i/, { rows: [{ ...invoice, unitId: OTHER_UNIT_ID }] }]]);
    await expect(new BillingService(db).upiPaymentLink(ctx('resident'), ROW_ID)).rejects.toThrow('Invoice not found');
  });

  it('only lets a Society Admin set a valid UPI ID', async () => {
    const { db } = fakeDb();
    const service = new BillingService(db);
    await expect(service.setUpiSettings(ctx('committee_member'), { upiId: 'a@sbi', payeeName: 'X' })).rejects.toBeInstanceOf(ForbiddenException);
    await expect(service.setUpiSettings(ctx('society_admin', null), { upiId: 'not a upi', payeeName: 'X' })).rejects.toBeInstanceOf(BadRequestException);
  });

  it('requires a 12-digit UTR for UPI claims', async () => {
    const { db } = fakeDb();
    await expect(new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 1000, method: 'upi', utrReference: 'T2312', idempotencyKey: 'k',
    })).rejects.toBeInstanceOf(BadRequestException);
  });

  it('rejects a UTR that was already submitted', async () => {
    const { db } = fakeDb([[/FROM invoices i/, { rows: [invoice] }], [/utr_reference = \$2/, { rows: [{}] }]]);
    await expect(new BillingService(db).recordPayment(ctx('resident'), {
      invoiceId: ROW_ID, amountPaise: 1000, method: 'upi', utrReference: '412345678901', idempotencyKey: 'k2',
    })).rejects.toBeInstanceOf(ConflictException);
  });
});

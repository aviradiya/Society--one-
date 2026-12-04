import { ConflictException, ServiceUnavailableException, UnauthorizedException } from '@nestjs/common';
import { RazorpayService, hmacHex, signaturesMatch } from './razorpay.service';
import { BillingService } from '../billing/billing.service';
import { OTHER_UNIT_ID, ROW_ID, SOCIETY_ID, UNIT_ID, ctx, fakeDb } from '../common/fake-db.spec-helper.spec';

const config = (values: Record<string, string>) => ({ get: (k: string) => values[k] }) as any;
const KEYS = { RAZORPAY_KEY_ID: 'rzp_test_key', RAZORPAY_KEY_SECRET: 'secret', RAZORPAY_WEBHOOK_SECRET: 'whsec' };
const invoice = { invoiceId: ROW_ID, invoiceNumber: '202612-A-101', unitNumber: 'A-101', totalPaise: '150000', paidPaise: '50000', status: 'part_paid', unitId: UNIT_ID };

function build(responders: any[] = [], values: Record<string, string> = KEYS) {
  const fake = fakeDb(responders);
  const billing = new BillingService(fake.db);
  const service = new RazorpayService(fake.db, billing, config(values));
  return { ...fake, billing, service };
}

describe('signatures', () => {
  it('matches only the exact HMAC', () => {
    const sig = hmacHex('secret', 'order_1|pay_1');
    expect(signaturesMatch(sig, sig)).toBe(true);
    expect(signaturesMatch(sig, hmacHex('secret', 'order_1|pay_2'))).toBe(false);
    expect(signaturesMatch(sig, 'not-hex')).toBe(false);
    expect(signaturesMatch(sig, undefined)).toBe(false);
  });
});

describe('RazorpayService', () => {
  it('explains when online payment is not set up', async () => {
    const { service } = build([], {});
    await expect(service.createOrder(ctx('resident'), { invoiceId: ROW_ID })).rejects.toBeInstanceOf(ServiceUnavailableException);
  });

  it('creates an order for the remaining balance and saves a pending payment', async () => {
    const { service, calls } = build([
      [/FROM invoices i/, { rows: [invoice] }],
      [/INSERT INTO payments/, { rows: [{ paymentId: ROW_ID }] }],
    ]);
    const fetcher = jest.fn(async () => ({ ok: true, status: 200, json: async () => ({ id: 'order_ABC' }) }));
    service.useFetch(fetcher);
    const result = await service.createOrder(ctx('resident'), { invoiceId: ROW_ID });
    expect(result).toMatchObject({ orderId: 'order_ABC', amountPaise: 100000, keyId: 'rzp_test_key' });
    const sent = JSON.parse((fetcher.mock.calls[0] as any)[1].body);
    expect(sent).toMatchObject({ amount: 100000, currency: 'INR', notes: { society_id: SOCIETY_ID, invoice_id: ROW_ID } });
    const insert = calls.find((c) => c.sql.includes('INSERT INTO payments'))!;
    expect(insert.sql).toContain("'pending'");
    expect(insert.params).toEqual([SOCIETY_ID, ROW_ID, 100000, 'order_ABC', 'razorpay:order_ABC']);
  });

  it('will not open an order for another flat\'s bill', async () => {
    const { service } = build([[/FROM invoices i/, { rows: [{ ...invoice, unitId: OTHER_UNIT_ID }] }]]);
    service.useFetch(jest.fn());
    await expect(service.createOrder(ctx('resident'), { invoiceId: ROW_ID })).rejects.toThrow('Invoice not found');
  });

  it('refuses a fully paid bill', async () => {
    const { service } = build([[/FROM invoices i/, { rows: [{ ...invoice, paidPaise: '150000' }] }]]);
    await expect(service.createOrder(ctx('resident'), { invoiceId: ROW_ID })).rejects.toBeInstanceOf(ConflictException);
  });

  it('rejects a checkout confirmation with a wrong signature', async () => {
    const { service } = build();
    await expect(service.confirmFromCheckout(ctx('resident'), {
      razorpayOrderId: 'order_1', razorpayPaymentId: 'pay_1', razorpaySignature: hmacHex('wrong', 'order_1|pay_1'),
    })).rejects.toBeInstanceOf(UnauthorizedException);
  });

  it('rejects a webhook with a bad signature', async () => {
    const { service } = build();
    await expect(service.handleWebhook(Buffer.from('{}'), 'abcd')).rejects.toBeInstanceOf(UnauthorizedException);
  });

  const webhookBody = (amount: number) => Buffer.from(JSON.stringify({
    event: 'order.paid',
    payload: { order: { entity: { id: 'order_1', notes: { society_id: SOCIETY_ID } } }, payment: { entity: { id: 'pay_1', amount } } },
  }));

  it('verifies the payment from a signed order.paid webhook', async () => {
    const { service, calls } = build([
      [/gateway_order_id = \$2 FOR UPDATE/, { rows: [{ id: ROW_ID, status: 'pending', amountPaise: '100000' }] }],
      [/FOR UPDATE OF p, i/, { rows: [{ id: ROW_ID, status: 'pending', amountPaise: '100000', invoiceId: ROW_ID, unitId: UNIT_ID, totalPaise: '150000', invoiceNumber: 'X', invoiceStatus: 'part_paid' }] }],
      [/AS paid FROM payments/, { rows: [{ paid: '50000' }] }],
    ]);
    const body = webhookBody(100000);
    const result = await service.handleWebhook(body, hmacHex('whsec', body));
    expect(result).toMatchObject({ status: 'verified', invoiceStatus: 'paid' });
    const verifyUpdate = calls.find((c) => c.sql.includes("SET status = 'verified'"))!;
    expect(verifyUpdate.params[2]).toBeNull();
  });

  it('is idempotent when the webhook arrives twice', async () => {
    const { service, calls } = build([[/gateway_order_id = \$2 FOR UPDATE/, { rows: [{ id: ROW_ID, status: 'verified', amountPaise: '100000' }] }]]);
    const body = webhookBody(100000);
    const result = await service.handleWebhook(body, hmacHex('whsec', body));
    expect(result).toMatchObject({ alreadyVerified: true });
    expect(calls.some((c) => c.sql.includes("'credit'"))).toBe(false);
  });

  it('does not verify when the captured amount differs', async () => {
    const { service, calls } = build([[/gateway_order_id = \$2 FOR UPDATE/, { rows: [{ id: ROW_ID, status: 'pending', amountPaise: '100000' }] }]]);
    const body = webhookBody(1);
    const result = await service.handleWebhook(body, hmacHex('whsec', body));
    expect(result).toMatchObject({ ignored: 'amount-mismatch' });
    expect(calls.some((c) => c.sql.includes("SET status = 'verified'"))).toBe(false);
  });
});

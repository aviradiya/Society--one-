import {
  BadRequestException, ConflictException, Injectable, Logger, ServiceUnavailableException, UnauthorizedException,
} from '@nestjs/common';
import { ConfigService } from '@nestjs/config';
import { createHmac, timingSafeEqual } from 'crypto';
import { TenantDatabaseService } from '../database/tenant-database.service';
import { BillingService } from '../billing/billing.service';
import { writeAudit } from '../common/audit';
import { TenantContext, assertUuid } from '../common/tenant-request';

const UUID_RE = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export function hmacHex(secret: string, payload: string | Buffer) {
  return createHmac('sha256', secret).update(payload).digest('hex');
}

/** Constant-time comparison of two hex signatures. */
export function signaturesMatch(expectedHex: string, receivedHex: unknown) {
  if (typeof receivedHex !== 'string' || !/^[0-9a-f]+$/i.test(receivedHex)) return false;
  const a = Buffer.from(expectedHex, 'hex');
  const b = Buffer.from(receivedHex, 'hex');
  return a.length === b.length && timingSafeEqual(a, b);
}

type FetchLike = (url: string, init: { method: string; headers: Record<string, string>; body: string }) =>
  Promise<{ ok: boolean; status: number; json(): Promise<any> }>;

/**
 * Online payment through Razorpay.
 * 1. The app asks for an order for a bill's remaining balance.
 * 2. Razorpay Checkout collects the money (UPI / card / netbanking).
 * 3. The payment is marked verified ONLY after a Razorpay signature check — either the
 *    checkout signature sent by the app, or the signed `order.paid` webhook. Both paths are
 *    idempotent, so whichever arrives second does nothing.
 */
@Injectable()
export class RazorpayService {
  private readonly logger = new Logger(RazorpayService.name);
  private fetcher: FetchLike = (url, init) => fetch(url, init);

  constructor(
    private readonly tenantDb: TenantDatabaseService,
    private readonly billing: BillingService,
    private readonly config: ConfigService,
  ) {}

  /** For tests. */
  useFetch(fetcher: FetchLike) {
    this.fetcher = fetcher;
  }

  private keys() {
    const keyId = this.config.get<string>('RAZORPAY_KEY_ID');
    const keySecret = this.config.get<string>('RAZORPAY_KEY_SECRET');
    if (!keyId || !keySecret) throw new ServiceUnavailableException('Online payment is not set up yet. Please pay by UPI/cash and inform the office.');
    return { keyId, keySecret };
  }

  async createOrder(ctx: TenantContext, body: Record<string, unknown>) {
    const { keyId, keySecret } = this.keys();
    const invoiceId = assertUuid(body.invoiceId, 'invoiceId');
    const invoice = await this.tenantDb.withSociety(ctx.societyId, (client) => this.billing.loadVisibleInvoice(client, ctx, invoiceId));
    if (invoice.status === 'void') throw new ConflictException('This bill was cancelled');
    const amount = invoice.balancePaise;
    if (amount <= 0) throw new ConflictException('This bill is already fully paid');
    if (amount < 100) throw new BadRequestException('Online payment needs at least ₹1');

    const response = await this.fetcher('https://api.razorpay.com/v1/orders', {
      method: 'POST',
      headers: {
        'Content-Type': 'application/json',
        Authorization: `Basic ${Buffer.from(`${keyId}:${keySecret}`).toString('base64')}`,
      },
      body: JSON.stringify({
        amount, currency: 'INR', receipt: String(invoice.invoiceNumber).slice(0, 40),
        notes: { society_id: ctx.societyId, invoice_id: invoiceId },
      }),
    });
    const order = await response.json().catch(() => ({}));
    if (!response.ok || typeof order?.id !== 'string') {
      this.logger.warn(`Razorpay order failed (${response.status}): ${order?.error?.description ?? 'unknown error'}`);
      throw new ServiceUnavailableException('Payment could not be started. Please try again.');
    }

    const payment = await this.tenantDb.withSociety(ctx.societyId, async (client) => {
      const result = await client.query(
        `INSERT INTO payments (society_id, invoice_id, amount_paise, method, status, gateway_name, gateway_order_id, idempotency_key)
         VALUES ($1,$2,$3,'gateway','pending','razorpay',$4,$5)
         RETURNING id AS "paymentId"`,
        [ctx.societyId, invoiceId, amount, order.id, `razorpay:${order.id}`],
      );
      await writeAudit(client, ctx.societyId, ctx.membership.userId, 'payment.gateway_order_created', 'payment', result.rows[0].paymentId, { orderId: order.id, amount });
      return result.rows[0];
    });
    return {
      paymentId: payment.paymentId, orderId: order.id, amountPaise: amount, currency: 'INR', keyId,
      invoiceNumber: invoice.invoiceNumber, unitNumber: invoice.unitNumber,
    };
  }

  /** Called by the app right after Razorpay Checkout succeeds. */
  async confirmFromCheckout(ctx: TenantContext, body: Record<string, unknown>) {
    const { keySecret } = this.keys();
    const orderId = typeof body.razorpayOrderId === 'string' ? body.razorpayOrderId : '';
    const gatewayPaymentId = typeof body.razorpayPaymentId === 'string' ? body.razorpayPaymentId : '';
    if (!orderId || !gatewayPaymentId) throw new BadRequestException('Razorpay order and payment IDs are required');
    if (!signaturesMatch(hmacHex(keySecret, `${orderId}|${gatewayPaymentId}`), body.razorpaySignature)) {
      throw new UnauthorizedException('Payment signature is invalid');
    }
    return this.markPaid(ctx.societyId, orderId, gatewayPaymentId, null, 'checkout');
  }

  /** Razorpay → server. No login; trust comes only from the HMAC signature over the raw body. */
  async handleWebhook(rawBody: Buffer | undefined, signature: unknown) {
    const secret = this.config.get<string>('RAZORPAY_WEBHOOK_SECRET');
    if (!secret) throw new ServiceUnavailableException('Webhook is not configured');
    if (!rawBody || !signaturesMatch(hmacHex(secret, rawBody), signature)) throw new UnauthorizedException('Invalid signature');
    let event: any;
    try { event = JSON.parse(rawBody.toString('utf8')); } catch { throw new BadRequestException('Invalid JSON'); }
    if (event?.event !== 'order.paid') return { received: true, ignored: event?.event ?? 'unknown' };
    const order = event.payload?.order?.entity;
    const payment = event.payload?.payment?.entity;
    const societyId = order?.notes?.society_id;
    if (typeof societyId !== 'string' || !UUID_RE.test(societyId) || typeof order?.id !== 'string' || typeof payment?.id !== 'string') {
      this.logger.warn('Razorpay webhook without Society One notes; ignored');
      return { received: true, ignored: 'not-ours' };
    }
    const amount = Number(payment.amount);
    return this.markPaid(societyId, order.id, payment.id, Number.isSafeInteger(amount) ? amount : null, 'webhook');
  }

  private async markPaid(societyId: string, orderId: string, gatewayPaymentId: string, capturedAmount: number | null, source: string) {
    let verified: Awaited<ReturnType<BillingService['applyVerification']>> | null = null;
    const result = await this.tenantDb.withSociety(societyId, async (client): Promise<Record<string, unknown>> => {
      const found = await client.query(
        `SELECT id, status, amount_paise AS "amountPaise" FROM payments
         WHERE society_id = $1 AND gateway_name = 'razorpay' AND gateway_order_id = $2 FOR UPDATE`,
        [societyId, orderId],
      );
      const row = found.rows[0];
      if (!row) return { received: true, ignored: 'unknown-order' };
      if (row.status === 'verified') return { paymentId: row.id, status: 'verified', alreadyVerified: true };
      if (capturedAmount !== null && capturedAmount !== Number(row.amountPaise)) {
        await writeAudit(client, societyId, null, 'payment.gateway_amount_mismatch', 'payment', row.id, { orderId, capturedAmount, expected: Number(row.amountPaise) });
        return { received: true, ignored: 'amount-mismatch' };
      }
      await client.query(
        `UPDATE payments SET gateway_payment_id = $3 WHERE society_id = $1 AND id = $2`,
        [societyId, row.id, gatewayPaymentId],
      );
      verified = await this.billing.applyVerification(client, societyId, null, row.id, true);
      await writeAudit(client, societyId, null, 'payment.gateway_confirmed', 'payment', row.id, { source, gatewayPaymentId });
      return { ...verified };
    });
    if (verified) this.billing.paymentReceived(societyId, verified);
    return result;
  }
}

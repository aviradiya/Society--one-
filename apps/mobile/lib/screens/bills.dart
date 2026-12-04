import 'package:flutter/material.dart';
import 'package:razorpay_flutter/razorpay_flutter.dart';

import '../api.dart';
import '../widgets.dart';

class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final listKey = GlobalKey<LoadingListState>();
  final razorpay = Razorpay();

  @override
  void initState() {
    super.initState();
    razorpay.on(Razorpay.EVENT_PAYMENT_SUCCESS, _onSuccess);
    razorpay.on(Razorpay.EVENT_PAYMENT_ERROR, _onError);
  }

  @override
  void dispose() {
    razorpay.clear();
    super.dispose();
  }

  Future<void> _onSuccess(PaymentSuccessResponse r) async {
    await attempt(context, () async {
      await Api.instance.post('/society/billing/online/confirm', {
        'razorpayOrderId': r.orderId, 'razorpayPaymentId': r.paymentId, 'razorpaySignature': r.signature,
      });
    }, success: 'પેમેન્ટ સફળ ✅');
    listKey.currentState?.refresh();
  }

  void _onError(PaymentFailureResponse r) {
    showMessage(context, r.message?.isNotEmpty == true ? 'પેમેન્ટ ન થયું: ${r.message}' : 'પેમેન્ટ ન થયું');
  }

  Future<void> payOnline(Map<String, dynamic> invoice) async {
    await attempt(context, () async {
      final order = await Api.instance.post('/society/billing/online/order', {'invoiceId': invoice['invoiceId']}) as Map;
      razorpay.open({
        'key': order['keyId'],
        'amount': order['amountPaise'],
        'currency': 'INR',
        'order_id': order['orderId'],
        'name': widget.membership.societyName,
        'description': 'Bill ${order['invoiceNumber']}',
        'prefill': {'contact': widget.membership.json['phone'] ?? ''},
      });
    });
  }

  /// For money already sent by UPI/bank: the office verifies it before the bill is marked paid.
  Future<void> reportPaid(Map<String, dynamic> invoice) async {
    final utr = await askText(context, 'UPI / બેંક Transaction ID (UTR)', hint: '12 અંકનો UTR નંબર');
    if (utr == null || utr.isEmpty || !mounted) return;
    await attempt(context, () async {
      await Api.instance.post('/society/billing/payments', {
        'invoiceId': invoice['invoiceId'], 'amountPaise': invoice['balancePaise'], 'method': 'upi',
        'utrReference': utr, 'idempotencyKey': '${invoice['invoiceId']}-$utr',
      });
    }, success: 'નોંધાયું. ઓફિસ ચકાસશે પછી બિલ ભરાયેલું દેખાશે.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return LoadingList(
      key: listKey,
      load: () async => ((await Api.instance.get('/society/billing/invoices?pageSize=24')) as Map)['items'] as List,
      empty: 'હજુ કોઈ બિલ નથી.',
      itemBuilder: (context, inv, refresh) {
        final balance = (inv['balancePaise'] as num?) ?? 0;
        final open = balance > 0 && inv['status'] != 'void';
        final period = (inv['billingPeriod'] as String? ?? '').split('T').first;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(period.length >= 7 ? 'મહિનો ${period.substring(0, 7)}' : 'બિલ', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                StatusChip(inv['status'] as String),
              ]),
              const SizedBox(height: 6),
              Text('કુલ ${rupees(inv['totalPaise'])} · ભર્યા ${rupees(inv['paidPaise'])} · બાકી ${rupees(balance)}'),
              Text('છેલ્લી તારીખ: ${shortDate(inv['dueDate'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
              if (open) ...[
                const SizedBox(height: 10),
                Row(children: [
                  Expanded(child: FilledButton(onPressed: () => payOnline(inv), child: const Text('Online ભરો'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: () => reportPaid(inv), child: const Text('UPI થી ભર્યા'))),
                ]),
              ],
            ]),
          ),
        );
      },
    );
  }
}

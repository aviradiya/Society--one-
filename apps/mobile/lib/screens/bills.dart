import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../widgets.dart';
import '../localization.dart';
import 'resident_home.dart' show billMonth;

/// Resident pays the society directly by UPI (no gateway):
/// 1. "Pay via UPI" opens GPay / PhonePe / Paytm / BHIM with the society's UPI ID and exact amount.
/// 2. After paying, the resident enters the 12-digit UTR from the UPI app.
/// 3. The office checks the bank statement and marks it verified; the bill then shows Paid.
class BillsScreen extends StatefulWidget {
  const BillsScreen({super.key, required this.membership, this.mine = false});
  final Membership membership;
  /// Only my own flat's bills (used for office members who also live in a flat).
  final bool mine;
  @override
  State<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends State<BillsScreen> {
  final listKey = GlobalKey<LoadingListState>();
  bool _upiConfigured = false;
  bool _checkingUpi = true;

  @override
  void initState() {
    super.initState();
    _loadUpiSettings();
  }

  Future<void> _loadUpiSettings() async {
    try {
      final settings = await Api.instance.get('/society/billing/upi-settings') as Map;
      if (!mounted) return;
      setState(() {
        _upiConfigured = (settings['upiId'] as String?)?.trim().isNotEmpty == true;
        _checkingUpi = false;
      });
    } catch (_) {
      if (mounted) setState(() { _upiConfigured = false; _checkingUpi = false; });
    }
  }

  Future<void> payByUpi(Map<String, dynamic> invoice) async {
    Map link;
    try {
      link = await Api.instance.get('/society/billing/invoices/${invoice['invoiceId']}/upi') as Map;
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
      return;
    }
    final opened = await launchUrl(Uri.parse(link['upiUri'] as String), mode: LaunchMode.externalApplication).catchError((_) => false);
    if (!mounted) return;
    if (!opened) {
      showMessage(context, '${tr(context, 'No UPI app found. Pay this amount to the UPI ID, then tap I have paid:')} ${rupees(link['amountPaise'])} → ${link['upiId']}');
    }
    // Give the resident time to finish in the UPI app, then ask for the reference.
    await Future<void>.delayed(const Duration(milliseconds: 600));
    if (mounted) await reportPaid(invoice, upiId: link['upiId'] as String?);
  }

  Future<void> reportPaid(Map<String, dynamic> invoice, {String? upiId}) async {
    final utr = await askText(
      context,
      tr(context, 'Enter the UTR / UPI reference'),
      hint: '${tr(context, '12-digit number from your UPI app')}${upiId != null ? ' ($upiId)' : ''}',
      keyboard: TextInputType.number,
    );
    if (utr == null || utr.isEmpty || !mounted) return;
    if (!RegExp(r'^\d{12}$').hasMatch(utr)) {
      showMessage(context, tr(context, 'The UTR is 12 digits. You can find it in the payment details in your UPI app.'));
      return;
    }
    await attempt(context, () async {
      await Api.instance.post('/society/billing/payments', {
        'invoiceId': invoice['invoiceId'], 'amountPaise': invoice['payablePaise'] ?? invoice['balancePaise'], 'method': 'upi',
        'utrReference': utr, 'idempotencyKey': '${invoice['invoiceId']}-$utr',
      });
    }, success: tr(context, 'Thank you. The office will verify your payment and mark the bill paid.'));
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return LoadingList(
      key: listKey,
      load: () async => ((await Api.instance.get('/society/billing/invoices?pageSize=24${widget.mine ? '&mine=true' : ''}')) as Map)['items'] as List,
      empty: tr(context, 'No bills yet.'),
      itemBuilder: (context, inv, refresh) {
        final balance = (inv['balancePaise'] as num?) ?? 0;
        // Already reported (UTR entered) and waiting for the office: don't invite paying again.
        final waiting = (inv['claimedPaise'] as num?) ?? 0;
        final payable = (inv['payablePaise'] as num?) ?? balance;
        final open = payable > 0 && inv['status'] != 'void';
        // Red = still to pay, green = paid, orange = paid by UPI and waiting for the office.
        final MaterialColor color = inv['status'] == 'void' ? Colors.grey : !open ? Colors.green : waiting > 0 ? Colors.orange : Colors.red;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          color: color.shade50,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color.shade300, width: 1.5)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('${tr(context, 'Maintenance')} · ${billMonth(context, inv['billingPeriod'] as String?)}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                StatusChip(inv['status'] as String),
              ]),
              const SizedBox(height: 6),
              Text('${tr(context, 'Total')} ${rupees(inv['totalPaise'])} · ${tr(context, 'Paid')} ${rupees(inv['paidPaise'])} · ${tr(context, 'Due')} ${rupees(balance)}'),
              Text([
                '${tr(context, 'Due date:')} ${shortDate(inv['dueDate'] as String?)}',
                if (inv['invoiceNumber'] != null) '${tr(context, 'Bill no.')} ${inv['invoiceNumber']}',
              ].join(' · '), style: Theme.of(context).textTheme.bodySmall),
              if (waiting > 0 && inv['status'] != 'void') ...[
                const SizedBox(height: 6),
                Text('⏳ ${rupees(waiting)} ${tr(context, 'paid, waiting for the office to verify')}', style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600)),
              ],
              if (open) ...[
                const SizedBox(height: 10),
                if (_checkingUpi)
                  const LinearProgressIndicator()
                else if (_upiConfigured) ...[
                  Row(children: [
                    Expanded(child: FilledButton.icon(onPressed: () => payByUpi(inv), icon: const Icon(Icons.currency_rupee), label: Text('${tr(context, 'Pay')} ${rupees(payable)} ${tr(context, 'via UPI')}'))),
                  ]),
                  TextButton(onPressed: () => reportPaid(inv), child: Text(tr(context, 'Already paid? Enter UTR'))),
                ] else ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(tr(context, 'Online UPI payments are not set up by the society yet. Please contact the office.')),
                  ),
                ],
              ],
            ]),
          ),
        );
      },
    );
  }
}

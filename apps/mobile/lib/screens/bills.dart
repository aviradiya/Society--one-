import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import '../localization.dart';
import 'resident_home.dart' show billMonth;

/// Resident's bills: red = to pay, green = paid. Payment is made at the society office,
/// which records it in the app; there is no online payment.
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
              if (open && waiting == 0) ...[
                const SizedBox(height: 10),
                // No online payment in the app: members pay the society office (cash / cheque).
                Text(tr(context, 'Please pay at the society office.'), style: TextStyle(color: color.shade800, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        );
      },
    );
  }
}

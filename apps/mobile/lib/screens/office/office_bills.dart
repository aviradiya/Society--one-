import 'package:flutter/material.dart';
import '../../localization.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'office_widgets.dart';

const paymentMethods = <String, String>{'cash': 'Cash', 'upi': 'UPI', 'bank_transfer': 'Bank transfer', 'cheque': 'Cheque', 'other': 'Other'};

/// Office: all flats' bills for a month — create bills, record cash/cheque, cancel.
class OfficeBillsScreen extends StatefulWidget {
  const OfficeBillsScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<OfficeBillsScreen> createState() => _OfficeBillsScreenState();
}

class _OfficeBillsScreenState extends State<OfficeBillsScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  List<dynamic>? invoices;
  Map<String, dynamic>? summary;
  String? error;

  bool get isAdmin => widget.membership.role == 'society_admin';

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(load);
    load();
  }

  @override
  void dispose() {
    dataChanged.removeListener(load);
    super.dispose();
  }

  Future<void> load() async {
    setState(() { invoices = null; summary = null; error = null; });
    try {
      // The server returns at most 100 per page; big societies need every page.
      final all = <dynamic>[];
      for (var page = 1; page <= 50; page++) {
        final data = await Api.instance.get('/society/billing/invoices?period=${isoMonth(month)}&page=$page&pageSize=100') as Map;
        final items = data['items'] as List? ?? [];
        all.addAll(items);
        if (items.length < 100) break;
      }
      Map<String, dynamic>? monthSummary;
      try {
        final from = '${isoMonth(month)}-01';
        final to = isoDay(DateTime(month.year, month.month + 1, 0));
        final data = await Api.instance.get('/society/reports/summary?from=$from&to=$to') as Map;
        monthSummary = Map<String, dynamic>.from(data);
      } catch (_) {
        // Bills remain usable even if the optional monthly summary is unavailable.
      }
      if (mounted) setState(() {
        invoices = all;
        summary = monthSummary;
      });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  void shiftMonth(int delta) {
    setState(() => month = DateTime(month.year, month.month + delta));
    load();
  }

  Future<void> createBills() async {
    var due = DateTime(month.year, month.month, 10);
    final go = await showFormSheet<bool>(context, title: '${tr(context, 'Create bills')} · ${monthLabelTr(context, month)}', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr(context, 'One bill for every active flat, using the charges in More → Monthly charges. A flat is never billed twice for the same month.')),
        fieldGap,
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text('${tr(context, 'Due date:')} ${isoDay(due)}'),
          onPressed: () async {
            final picked = await showDatePicker(context: ctx, initialDate: due, firstDate: DateTime(month.year, month.month), lastDate: DateTime(month.year + 1, 12, 31));
            if (picked != null) setSheet(() => due = picked);
          },
        ),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(context, 'Create bills for all flats'))),
      ],
    ));
    if (go != true || !mounted) return;
    Map? result;
    final ok = await attempt(context, () async {
      result = await Api.instance.post('/society/billing/invoices/generate', {'billingPeriod': isoMonth(month), 'dueDate': isoDay(due)}) as Map?;
    });
    if (!ok || !mounted) return;
    final r = result ?? {};
    final missing = (r['skippedMissingArea'] as List?)?.join(', ') ?? '';
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text(tr(context, 'Bills created')),
      content: Text([
        '${r['created'] ?? 0} ${tr(context, 'new bills')} · ${tr(context, 'Total')} ${rupees(r['totalPaise'])}',
        if ((r['alreadyBilled'] as num? ?? 0) > 0) '${r['alreadyBilled']} ${tr(context, 'flats were already billed.')}',
        if (missing.isNotEmpty) '${tr(context, 'Skipped (area missing):')} $missing',
      ].join('\n\n')),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(context, 'OK'))),
        FilledButton.icon(
          icon: const Icon(Icons.share),
          label: Text(tr(context, 'Tell the WhatsApp group')),
          onPressed: () { Navigator.pop(ctx); shareToWhatsApp(context, billsReadyMessage(due)); },
        ),
      ],
    ));
    load();
  }

  String billsReadyMessage(DateTime due) =>
      '🧾 *Maintenance bills for ${monthLabel(month)}* are ready in the DigiNest app.\n\n'
      'Please pay by *${isoDay(due)}* with the "Pay by UPI" button in the app, then enter the UTR.\n'
      'Paid already? Ignore this message. 🙏';

  /// Group reminder never lists flats or amounts — dues stay private.
  String reminderMessage(int pendingFlats) =>
      '🔔 *Reminder: ${monthLabel(month)} maintenance*\n\n'
      '$pendingFlats flats have not paid yet. Please open the DigiNest app → Bills → Pay by UPI.\n'
      'If you have already paid, please enter your UTR in the app so the office can confirm. 🙏';

  Future<void> recordPayment(Map<String, dynamic> inv) async {
    final payable = (inv['payablePaise'] as num?) ?? (inv['balancePaise'] as num?) ?? 0;
    final amount = TextEditingController(text: (payable / 100).toStringAsFixed(0));
    final reference = TextEditingController();
    var method = 'cash';
    final go = await showFormSheet<bool>(context, title: '${tr(context, 'Payment from flat')} ${inv['unitNumber']}', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${tr(context, 'Due')} ${rupees(payable)}'),
        fieldGap,
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: box(tr(context, 'Amount received'), prefix: '₹ ')),
        fieldGap,
        Wrap(spacing: 8, children: [
          // Online UPI / bank transfer removed: the society collects cash or cheque.
          for (final e in paymentMethods.entries.where((e) => e.key != 'upi' && e.key != 'bank_transfer'))
            ChoiceChip(label: Text(tr(context, e.value)), selected: method == e.key, onSelected: (_) => setSheet(() => method = e.key)),
        ]),
        fieldGap,
        TextField(controller: reference, decoration: box(method == 'cheque' ? tr(context, 'Cheque number') : tr(context, 'UTR / reference'), hint: method == 'cash' ? tr(context, 'Optional') : null)),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(context, 'Save payment'))),
      ],
    ));
    if (go != true || !mounted) return;
    final paise = toPaise(amount.text);
    if (paise == null) {
      showMessage(context, tr(context, 'Enter a valid amount'));
      return;
    }
    if ((method == 'upi' || method == 'bank_transfer') && reference.text.trim().isEmpty) {
      showMessage(context, tr(context, 'UTR / reference is needed for UPI and bank transfer'));
      return;
    }
    await attempt(context, () => Api.instance.post('/society/billing/payments', {
      'invoiceId': inv['invoiceId'], 'amountPaise': paise, 'method': method,
      'utrReference': reference.text.trim().isEmpty ? null : reference.text.trim(),
      'idempotencyKey': '${inv['invoiceId']}-${DateTime.now().millisecondsSinceEpoch}', 'verifyNow': true,
    }), success: tr(context, 'Payment saved. Bill updated.'));
    load();
  }

  Future<void> cancelBill(Map<String, dynamic> inv) async {
    final reason = await askText(context, '${tr(context, 'Cancel bill of flat')} ${inv['unitNumber']}?', hint: tr(context, 'Reason, e.g. flat empty'));
    if (reason == null || reason.isEmpty || !mounted) return;
    await attempt(context, () => Api.instance.patch('/society/billing/invoices/${inv['invoiceId']}/void', {'reason': reason}), success: tr(context, 'Bill cancelled.'));
    load();
  }

  @override
  Widget build(BuildContext context) {
    final list = invoices;
    var total = 0, paid = 0, due = 0, paidFlats = 0, dueFlats = 0;
    for (final raw in list ?? const []) {
      final i = raw as Map;
      if (i['status'] == 'void') continue;
      total += ((i['totalPaise'] as num?) ?? 0).toInt();
      paid += ((i['paidPaise'] as num?) ?? 0).toInt();
      due += ((i['balancePaise'] as num?) ?? 0).toInt();
      if ((((i['payablePaise'] ?? i['balancePaise']) as num?) ?? 0) > 0) {
        dueFlats++;
      } else {
        paidFlats++;
      }
    }
    final children = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
        child: Row(children: [
          IconButton(onPressed: () => shiftMonth(-1), icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(monthLabelTr(context, month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge)),
          IconButton(onPressed: () => shiftMonth(1), icon: const Icon(Icons.chevron_right)),
        ]),
      ),
      if (summary != null)
        SectionTitle(tr(context, 'This month')),
      if (summary != null)
        StatGrid(children: [
          StatBox(label: tr(context, 'Billed'), value: rupees(summary!['billedPaise']), note: '${summary!['invoiceCount'] ?? 0} ${tr(context, 'bills')}', icon: Icons.receipt_long, accent: const Color(0xFF244E9A)),
          StatBox(label: tr(context, 'Collected'), value: rupees(summary!['collectedPaise']), icon: Icons.savings_outlined, accent: Colors.green.shade700),
          StatBox(label: tr(context, 'Expenses'), value: rupees(summary!['expensePaise']), icon: Icons.shopping_bag_outlined, accent: Colors.purple.shade400),
          StatBox(label: ((summary!['netPaise'] as num?) ?? 0) < 0 ? tr(context, 'Deficit') : tr(context, 'Surplus'), value: rupees((((summary!['netPaise'] as num?) ?? 0).abs())), icon: (((summary!['netPaise'] as num?) ?? 0) < 0) ? Icons.trending_down : Icons.trending_up,
              accent: (((summary!['netPaise'] as num?) ?? 0) < 0) ? Colors.red.shade600 : Colors.teal.shade600),
          StatBox(label: tr(context, 'Total dues'), value: rupees(summary!['outstandingPaise']), note: '${summary!['unitsWithDues'] ?? 0} ${tr(context, 'flats')}', icon: Icons.warning_amber_rounded, accent: Colors.orange.shade800),
          if (((summary!['pendingVerificationCount'] as num?) ?? 0) > 0)
            StatBox(label: tr(context, 'To verify'), value: rupees(summary!['pendingVerificationPaise']), note: '${summary!['pendingVerificationCount'] ?? 0} ${tr(context, 'payments')}', icon: Icons.fact_check_outlined, accent: Colors.indigo.shade400),
        ]),
      if (list != null && list.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
            Icon(Icons.check_circle, color: Colors.green.shade700, size: 20),
            Text(' $paidFlats ${tr(context, 'paid')}   ', style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold)),
            Icon(Icons.error, color: Colors.red.shade700, size: 20),
            Text(' $dueFlats ${tr(context, 'not paid')}', style: TextStyle(color: Colors.red.shade800, fontWeight: FontWeight.bold)),
          ]),
        ),
      if (isAdmin)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          // Once this month's bills exist, a big button invited making them again by mistake.
          // It stays (as a light button) for flats added later; the server never bills a flat twice.
          child: list != null && list.isNotEmpty
              ? OutlinedButton.icon(onPressed: createBills, icon: const Icon(Icons.post_add), label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(context, 'Bill newly added flats'), maxLines: 1)))
              : FilledButton.icon(onPressed: createBills, icon: const Icon(Icons.post_add), label: Text('${tr(context, 'Create bills')} · ${monthLabelTr(context, month)}')),
        ),
      if (list != null && list.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Row(children: [
            Expanded(child: WhatsAppShareButton(label: tr(context, 'Bills ready'), text: () {
              final first = list.cast<Map>().map((i) => DateTime.tryParse('${i['dueDate']}')).whereType<DateTime>().toList();
              return billsReadyMessage(first.isEmpty ? DateTime(month.year, month.month, 10) : first.first);
            })),
            const SizedBox(width: 8),
            Expanded(child: WhatsAppShareButton(label: tr(context, 'Reminder'), text: () => reminderMessage(
                list.cast<Map>().where((i) => i['status'] != 'void' && ((i['balancePaise'] as num?) ?? 0) > 0).length))),
          ]),
        ),
    ];
    if (error != null) {
      children.add(Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center)));
    } else if (list == null) {
      children.add(const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())));
    } else if (list.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(32), child: Text(tr(context, 'No bills for this month yet.'), textAlign: TextAlign.center)));
    } else {
      for (final raw in list) {
        final inv = Map<String, dynamic>.from(raw as Map);
        final balance = (inv['balancePaise'] as num?) ?? 0;
        // Reported by the flat (UTR entered), not yet checked: verify it under Office → UPI payments to check.
        final waiting = (inv['claimedPaise'] as num?) ?? 0;
        final payable = (inv['payablePaise'] as num?) ?? balance;
        final open = payable > 0 && inv['status'] != 'void';
        // Red = not paid, green = paid, orange = paid by UPI and waiting to be checked, grey = cancelled.
        final voided = inv['status'] == 'void';
        final MaterialColor color = voided ? Colors.grey : !open ? Colors.green : waiting > 0 ? Colors.orange : Colors.red;
        children.add(Card(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color.shade300, width: 1.5)),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: isAdmin && open ? () => recordPayment(inv) : null,
            child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Icon(voided ? Icons.block : !open ? Icons.check_circle : waiting > 0 ? Icons.hourglass_top : Icons.error, color: color.shade700, size: 28),
                const SizedBox(width: 10),
                Expanded(child: Text(inv['unitNumber'] as String? ?? '—', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18))),
                Text(rupees(open ? payable : inv['totalPaise']), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: color.shade800)),
              ]),
              const SizedBox(height: 4),
              // The big amount above says it all; the breakdown only matters for a part payment.
              if (open && ((inv['paidPaise'] as num?) ?? 0) > 0)
                Text('${tr(context, 'Total')} ${rupees(inv['totalPaise'])} · ${tr(context, 'Paid')} ${rupees(inv['paidPaise'])} · ${tr(context, 'Due')} ${rupees(balance)}'),
              Text('${tr(context, 'Due date')} ${shortDate(inv['dueDate'] as String?)} · ${inv['invoiceNumber'] ?? ''}', style: Theme.of(context).textTheme.bodySmall),
              if (waiting > 0 && inv['status'] != 'void')
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text('⏳ ${rupees(waiting)} ${tr(context, 'paid by UPI, waiting to verify')}',
                      style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600)),
                ),
              if (isAdmin && open)
                Wrap(spacing: 4, children: [
                  TextButton.icon(onPressed: () => recordPayment(inv), icon: const Icon(Icons.payments_outlined), label: Text(tr(context, 'Record payment'))),
                  if (((inv['paidPaise'] as num?) ?? 0) == 0 && waiting == 0) TextButton(style: TextButton.styleFrom(foregroundColor: Colors.red), onPressed: () => cancelBill(inv), child: Text(tr(context, 'Cancel bill'))),
                ]),
            ]),
          ),
          ),
        ));
      }
    }
    return RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.only(bottom: 88), children: children));
  }
}

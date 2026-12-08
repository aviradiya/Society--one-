import 'package:flutter/material.dart';
import '../../localization.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'office_widgets.dart';
import 'expense_checklist.dart';

/// Office dashboard: this month's money and the UPI payments waiting to be checked.
class OfficeHomeScreen extends StatefulWidget {
  const OfficeHomeScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<OfficeHomeScreen> createState() => _OfficeHomeScreenState();
}

class _OfficeHomeScreenState extends State<OfficeHomeScreen> {
  Map<String, dynamic>? summary;
  List<dynamic> payments = [];
  String? error;
  bool loading = true;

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
    final now = DateTime.now();
    final from = '${isoMonth(now)}-01';
    try {
      final s = await Api.instance.get('/society/reports/summary?from=$from&to=${isoDay(now)}') as Map;
      final p = await Api.instance.get('/society/billing/payments?status=claimed&pageSize=100') as Map;
      if (!mounted) return;
      setState(() {
        summary = Map<String, dynamic>.from(s);
        payments = p['items'] as List? ?? [];
        error = null;
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
    }
  }

  Future<void> verify(Map<String, dynamic> p) async {
    final ok = await confirm(context, 'Payment received?',
        body: 'Check your bank / UPI statement: ${rupees(p['amountPaise'])} from flat ${p['unitNumber']}, UTR ${p['utrReference'] ?? '—'}.',
        yes: 'Yes, received');
    if (!ok || !mounted) return;
    await attempt(context, () => Api.instance.patch('/society/billing/payments/${p['paymentId']}/verify'), success: 'Payment verified. Bill updated.');
    load();
  }

  Future<void> reject(Map<String, dynamic> p) async {
    final reason = await askText(context, 'Why reject this payment?', hint: 'e.g. Not received in bank');
    if (reason == null || reason.isEmpty || !mounted) return;
    await attempt(context, () => Api.instance.patch('/society/billing/payments/${p['paymentId']}/reject', {'reason': reason}), success: 'Payment rejected.');
    load();
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final children = <Widget>[];
    if (loading) {
      children.add(const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator())));
    } else if (error != null) {
      children.add(Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center)));
    } else {
      children.add(OfficeBanner(title: '', subtitle: '${widget.membership.societyName} · ${monthLabelTr(context, DateTime.now())}'));
      children.add(SectionTitle(tr(context, 'This month')));
      if (s != null) {
        final net = (s['netPaise'] as num?) ?? 0;
        children.add(StatGrid(children: [
          StatBox(label: tr(context, 'Billed'), value: rupees(s['billedPaise']), note: '${s['invoiceCount'] ?? 0} ${tr(context, 'bills')}', icon: Icons.receipt_long, accent: const Color(0xFF244E9A)),
          StatBox(label: tr(context, 'Collected'), value: rupees(s['collectedPaise']), icon: Icons.savings_outlined, accent: Colors.green.shade700),
          StatBox(label: tr(context, 'Expenses'), value: rupees(s['expensePaise']), icon: Icons.shopping_bag_outlined, accent: Colors.purple.shade400),
          StatBox(label: net < 0 ? tr(context, 'Deficit') : tr(context, 'Surplus'), value: rupees(net.abs()), icon: net < 0 ? Icons.trending_down : Icons.trending_up,
              accent: net < 0 ? Colors.red.shade600 : Colors.teal.shade600),
          StatBox(label: tr(context, 'Total dues'), value: rupees(s['outstandingPaise']), note: '${s['unitsWithDues'] ?? 0} ${tr(context, 'flats')}', icon: Icons.warning_amber_rounded, accent: Colors.orange.shade800),
          // Online UPI was removed; this only shows if old UPI payments are still waiting.
          if (((s['pendingVerificationCount'] as num?) ?? 0) > 0)
            StatBox(label: tr(context, 'To verify'), value: rupees(s['pendingVerificationPaise']), note: '${s['pendingVerificationCount'] ?? 0} ${tr(context, 'payments')}', icon: Icons.fact_check_outlined, accent: Colors.indigo.shade400),
        ]));
      }
      children.add(const ExpenseChecklist());
      // Online UPI was removed; the list only appears if old UPI payments are still waiting.
      if (payments.isNotEmpty) children.add(SectionTitle(tr(context, 'UPI payments to check'), trailing: Text('${payments.length}')));
      for (final raw in payments) {
        final p = Map<String, dynamic>.from(raw as Map);
        children.add(Card(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text('Flat ${p['unitNumber'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                Text(rupees(p['amountPaise']), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ]),
              const SizedBox(height: 4),
              Text('UTR ${p['utrReference'] ?? '—'} · ${shortDateTime(p['createdAt'] as String?)}'),
              Text('Bill ${p['invoiceNumber'] ?? ''}', style: Theme.of(context).textTheme.bodySmall),
              if (isAdmin) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: FilledButton(onPressed: () => verify(p), child: const Text('Received ✓'))),
                  const SizedBox(width: 8),
                  Expanded(child: OutlinedButton(onPressed: () => reject(p), child: const Text('Reject'))),
                ]),
              ],
            ]),
          ),
        ));
      }
    }
    return RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.only(bottom: 88), children: children));
  }
}

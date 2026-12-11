import 'package:flutter/material.dart';
import '../../localization.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'office_widgets.dart';
import 'expense_checklist.dart';
import 'accounts.dart';
import 'members.dart';
import '../rules.dart';
import '../gate.dart';
import '../guest_passes.dart';
import '../../theme.dart';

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

  void _openQuickAction(Widget screen, String title) {
    Navigator.push(context, MaterialPageRoute(
      builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: screen),
    ));
  }

  Widget _quickAction(BuildContext context, IconData icon, String label, VoidCallback onTap) {
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: OutlinedButton(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
            minimumSize: const Size(0, 58),
            foregroundColor: brandBlue,
            side: const BorderSide(color: cardBorder),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          ),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 19),
            const SizedBox(height: 4),
            FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600))),
          ]),
        ),
      ),
    );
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
      final billed = ((s?['billedPaise'] as num?) ?? 0).toDouble();
      final collected = ((s?['collectedPaise'] as num?) ?? 0).toDouble();
      final collectionRatio = billed <= 0 ? 0.0 : (collected / billed).clamp(0.0, 1.0);
      children.add(Container(
        margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          gradient: brandGradient,
          boxShadow: const [BoxShadow(color: Color(0x330B3B2E), blurRadius: 18, offset: Offset(0, 8))],
          borderRadius: BorderRadius.circular(20),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(widget.membership.societyName, maxLines: 1, overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 3),
          Text(monthLabelTr(context, DateTime.now()), style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('${tr(context, 'Collected')}  ${rupees(s?['collectedPaise'])}',
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600))),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: brandAmber, borderRadius: BorderRadius.circular(20)),
              child: Text('${collectionRatio == 0 ? 0 : (collectionRatio * 100).round()}%',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
            ),
          ]),
          const SizedBox(height: 7),
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: LinearProgressIndicator(value: collectionRatio, minHeight: 9,
                backgroundColor: Colors.white.withValues(alpha: 0.25), valueColor: const AlwaysStoppedAnimation<Color>(brandAmber)),
          ),
          const SizedBox(height: 6),
          Text('${tr(context, 'Billed')}  ${rupees(s?['billedPaise'])}',
              style: TextStyle(color: Colors.white.withValues(alpha: 0.85), fontSize: 12)),
        ]),
      ));
      if (isAdmin) {
        children.add(
        Card(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 2),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const Icon(Icons.door_front_door_outlined, color: brandBlue),
                const SizedBox(width: 8),
                Text(tr(context, 'Visitor Entry'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ]),
              const SizedBox(height: 8),
              Text(tr(context, 'Record visitors at the gate or create a QR pass for an expected guest.')),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12), minimumSize: const Size(0, 48)),
                  onPressed: () => _openQuickAction(const GuardGateScreen(), tr(context, 'Visitor Entry')),
                  icon: const Icon(Icons.login, size: 20),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(context, 'Gate Entry'), maxLines: 1, softWrap: false)),
                )),
                const SizedBox(width: 10),
                Expanded(child: FilledButton.icon(
                  style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 12), minimumSize: const Size(0, 48)),
                  onPressed: () => _openQuickAction(
                    GuestPassesScreen(membership: widget.membership),
                    tr(context, 'Pre-Approve Guest'),
                  ),
                  icon: const Icon(Icons.qr_code_2, size: 20),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(context, 'Pre-Approve'), maxLines: 1, softWrap: false)),
                )),
              ]),
            ]),
          ),
        ),
      );
      }
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(9, 8, 9, 4),
        child: Row(children: [
          _quickAction(context, Icons.add_card_outlined, '+ Expense',
              () => _openQuickAction(const SocietyAccountsScreen(initialTab: 1), 'Accounts · Expenses')),
          _quickAction(context, Icons.notifications_active_outlined, 'Remind', () {
            final dueFlats = (s?['unitsWithDues'] as num?)?.toInt() ?? 0;
            final message = '🔔 *Maintenance payment reminder*\\n\\n'
                '$dueFlats flats have pending maintenance dues. Please open DigiNest → Bills to check your payment status. '
                'If you have already paid, please ignore this message. 🙏';
            shareToWhatsApp(context, message);
          }),
          _quickAction(context, Icons.people_alt_outlined, 'Members',
              () => _openQuickAction(MembersScreen(membership: widget.membership), tr(context, 'Flats & Members'))),
          if (isAdmin) _quickAction(context, Icons.menu_book_outlined, 'Rules',
              () => _openQuickAction(RulesScreen(membership: widget.membership), 'Society Rules & Documents')),
        ]),
      ));
      children.add(SectionTitle(tr(context, 'This month')));
      if (s != null) {
        final net = (s['netPaise'] as num?) ?? 0;
        children.add(StatGrid(children: [
          StatBox(label: tr(context, 'Billed'), value: rupees(s['billedPaise']), note: '${s['invoiceCount'] ?? 0} ${tr(context, 'bills')}', icon: Icons.receipt_long, accent: brandBlue),
          StatBox(label: tr(context, 'Collected'), value: rupees(s['collectedPaise']), icon: Icons.savings_outlined, accent: Colors.green.shade700),
          StatBox(label: tr(context, 'Expenses'), value: rupees(s['expensePaise']), icon: Icons.shopping_bag_outlined, accent: const Color(0xFF115E59)),
          StatBox(label: net < 0 ? tr(context, 'Deficit') : tr(context, 'Surplus'), value: rupees(net.abs()), icon: net < 0 ? Icons.trending_down : Icons.trending_up,
              accent: net < 0 ? Colors.red.shade600 : Colors.teal.shade600),
          StatBox(label: tr(context, 'Total dues'), value: rupees(s['outstandingPaise']), note: '${s['unitsWithDues'] ?? 0} ${tr(context, 'flats')}', icon: Icons.warning_amber_rounded, accent: Colors.orange.shade800),
          // Online UPI was removed; this only shows if old UPI payments are still waiting.
          if (((s['pendingVerificationCount'] as num?) ?? 0) > 0)
            StatBox(label: tr(context, 'To verify'), value: rupees(s['pendingVerificationPaise']), note: '${s['pendingVerificationCount'] ?? 0} ${tr(context, 'payments')}', icon: Icons.fact_check_outlined, accent: const Color(0xFFD97706)),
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

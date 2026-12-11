import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

import '../api.dart';
import 'about.dart';
import 'vehicles.dart';
import 'amenity_bookings.dart';
import 'rules.dart';
import 'office/accounts.dart';
import 'office/more.dart' show UpiSettingsScreen;
import '../localization.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';
import 'office/office_widgets.dart' show monthLabelTr;

/// Opens a screen with its own top bar (used for Notices and Voting, which live under "More").
void openResidentPage(BuildContext context, String title, Widget screen) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: screen)));
}

/// "Dec 2026" from a billing period like "2026-12-01", in the app language.
String billMonth(BuildContext context, String? period) {
  final d = DateTime.tryParse((period ?? '').split('T').first);
  return d == null ? tr(context, 'Bill') : monthLabelTr(context, d);
}

/// Resident's first screen: everything that needs attention in one place.
/// Each card loads on its own, so one slow or failing part never blanks the whole screen.
class ResidentHomeScreen extends StatefulWidget {
  const ResidentHomeScreen({super.key, required this.membership, required this.goTo});
  final Membership membership;
  /// Switches the bottom tab, e.g. 'Bills' or 'Complaints'.
  final void Function(String tab) goTo;
  @override
  State<ResidentHomeScreen> createState() => _ResidentHomeScreenState();
}

class _ResidentHomeScreenState extends State<ResidentHomeScreen> {
  List<Map<String, dynamic>> waitingVisitors = const [];
  Timer? _visitorPoll;
  Map<String, dynamic>? bill;
  bool billsLoaded = false;

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(refresh);
    refresh();
    // Refresh pending gate approvals even when a push notification is delayed.
    _visitorPoll = Timer.periodic(const Duration(seconds: 10), (_) => _loadVisitors());
  }

  @override
  void dispose() {
    _visitorPoll?.cancel();
    dataChanged.removeListener(refresh);
    super.dispose();
  }

  static List<Map<String, dynamic>> _items(dynamic data) =>
      [for (final i in ((data as Map?)?['items'] as List?) ?? const []) Map<String, dynamic>.from(i as Map)];

  Future<void> refresh() async {
    await Future.wait([_loadVisitors(), _loadBill()]);
  }

  Future<void> _loadVisitors() async {
    try {
      final all = <Map<String, dynamic>>[];
      var page = 1;
      while (true) {
        final items = _items(await Api.instance.get('/society/visitors?mine=true&status=pending&pageSize=100&page=$page'));
        all.addAll(items);
        if (items.length < 100) break;
        page++;
      }
      if (mounted) setState(() => waitingVisitors = all.where(canDecide).toList());
    } catch (_) {}
  }

  Future<void> _loadBill() async {
    try {
      final items = _items(await Api.instance.get('/society/billing/invoices?pageSize=6'))
          .where((i) => i['status'] != 'void')
          .toList();
      // The oldest bill that still needs paying; if everything is paid, the newest bill.
      final unpaid = items.where((i) => ((i['payablePaise'] ?? i['balancePaise'] ?? 0) as num) > 0).toList();
      if (mounted) {
        setState(() {
          bill = unpaid.isNotEmpty ? unpaid.last : (items.isNotEmpty ? items.first : null);
          billsLoaded = true;
        });
      }
    } catch (_) {
      if (mounted) setState(() => billsLoaded = true);
    }
  }

  Future<void> decide(String id, String decision) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/decision', {'decision': decision}),
        success: tr(context, decision == 'approved' ? 'Approved' : 'Denied'));
    _loadVisitors();
  }

  Widget _card({required IconData icon, required Color color, required String title, required List<Widget> children, Color? background, Color? borderColor}) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      color: background,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: borderColor == null ? BorderSide.none : BorderSide(color: borderColor, width: 1.8),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(10)),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          ]),
          const SizedBox(height: 12),
          ...children,
        ]),
      ),
    );
  }

  Widget _visitorCard(Map<String, dynamic> v) {
    final id = v['visitorId'] as String;
    final type = visitorTypeLabels[v['visitorType']];
    const royalBlue = Color(0xFF1E40AF);
    const iconBlue = Color(0xFF1D4ED8);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 10, 12, 0),
      color: Colors.white,
      elevation: 3,
      shadowColor: royalBlue.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: royalBlue, width: 1.5),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(color: const Color(0xFFEFF6FF), borderRadius: BorderRadius.circular(10)),
              child: const Icon(Icons.doorbell_outlined, color: iconBlue),
            ),
            const SizedBox(width: 12),
            Expanded(child: Text(tr(context, 'Visitor at the gate'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 17))),
          ]),
          const SizedBox(height: 14),
          InkWell(
            onTap: () async {
              if (await showVisitorApproval(context, id)) _loadVisitors();
            },
            child: Row(children: [
              v['hasPhoto'] == true ? VisitorPhoto(visitorId: id) : const CircleAvatar(radius: 28, child: Icon(Icons.person)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(v['visitorName'] as String? ?? '', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
                  Text([if (type != null) tr(context, type), v['purpose'], shortDateTime(v['entryAt'] as String?).split(' ').last]
                      .whereType<String>()
                      .where((s) => s.isNotEmpty)
                      .join(' · ')),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.green,
                  minimumSize: const Size.fromHeight(46),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
                onPressed: () => decide(id, 'approved'),
                icon: const Icon(Icons.check, size: 18),
                label: Text(tr(context, 'Approve'), maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.red.shade700,
                  side: BorderSide(color: Colors.red.shade700),
                  minimumSize: const Size.fromHeight(46),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                ),
                onPressed: () => decide(id, 'rejected'),
                icon: const Icon(Icons.close, size: 18),
                label: Text(tr(context, 'Deny'), maxLines: 1, softWrap: false, overflow: TextOverflow.visible),
              ),
            ),
          ]),
        ]),
      ),
    );
  }

  Future<void> _createGuestPass() async {
    final name = TextEditingController();
    String purpose = 'Guest';
    final flat = TextEditingController();
    bool sending = false;
    final pass = await showModalBottomSheet<Map<String, dynamic>>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.viewInsetsOf(ctx).bottom + 24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Pre-Approve Guest', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(controller: name, autofocus: true, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Visitor name *')),
          if (widget.membership.role == 'society_admin') ...[
            const SizedBox(height: 12),
            TextField(controller: flat, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Flat number *', hintText: 'e.g. A-101')),
          ],
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: purpose, decoration: const InputDecoration(labelText: 'Purpose'),
            items: const ['Guest', 'Delivery', 'Cab', 'Service'].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: (v) => setSheet(() => purpose = v ?? 'Guest'),
          ),
          const SizedBox(height: 18),
          FilledButton.icon(
            onPressed: sending ? null : () async {
              if (name.text.trim().isEmpty) { showMessage(ctx, 'Enter visitor name'); return; }
              if (widget.membership.role == 'society_admin' && flat.text.trim().isEmpty) { showMessage(ctx, 'Enter flat number'); return; }
              setSheet(() => sending = true);
              try {
                final result = Map<String, dynamic>.from(await Api.instance.post('/visitors/pre-approve', {
                  'visitorName': name.text.trim(), 'purpose': purpose,
                  if (widget.membership.role == 'society_admin') 'flatNumber': flat.text.trim(),
                }) as Map);
                if (ctx.mounted) Navigator.pop(ctx, result);
              } catch (e) {
                if (ctx.mounted) { showMessage(ctx, 'Could not create pass: $e'); setSheet(() => sending = false); }
              }
            },
            icon: const Icon(Icons.qr_code_2), label: Text(sending ? 'Creating…' : 'Generate QR Pass'),
          ),
        ]),
      )),
    );
    name.dispose();
    flat.dispose();
    if (pass == null || !mounted) return;
    final shareText = 'DigiNest Visitor Pass\nSociety: ${widget.membership.societyName}\nFlat: ${pass['flatNumber']}\nVisitor: ${pass['visitorName']}\nPurpose: ${pass['purpose']}\nPass Code: ${pass['passCode']}\nShow this QR / code at the society gate. Valid: today.';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Visitor QR Pass'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(widget.membership.societyName, style: const TextStyle(fontWeight: FontWeight.bold)),
          Text('Flat ${pass['flatNumber']}'),
          const SizedBox(height: 12),
          QrImageView(data: pass['qrPayload'] as String, size: 190, backgroundColor: Colors.white),
          const SizedBox(height: 8),
          const Text('6-DIGIT PASS CODE', style: TextStyle(fontSize: 11, letterSpacing: 1.2, color: Colors.grey)),
          Text('${pass['passCode']}', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold, letterSpacing: 5)),
          Text('${pass['visitorName']} · ${pass['purpose']}'),
          const SizedBox(height: 8),
          const Text('Show this QR code or pass code to the security guard. Valid today only.', textAlign: TextAlign.center),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
          FilledButton.icon(
            onPressed: () => Share.share(shareText, subject: 'DigiNest Visitor Pass'),
            icon: const Icon(Icons.share), label: const Text('Share Pass on WhatsApp'),
          ),
        ],
      ),
    );
  }

  Widget _billCard() {
    final b = bill;
    if (b == null) {
      return _card(
        icon: Icons.receipt_long_outlined,
        color: Colors.blue,
        title: tr(context, 'Your bill'),
        children: [Text(billsLoaded ? tr(context, 'No bills yet.') : '…')],
      );
    }
    final payable = ((b['payablePaise'] ?? b['balancePaise'] ?? 0) as num);
    final waiting = ((b['claimedPaise'] ?? 0) as num);
    final paid = payable <= 0;
    final MaterialColor tone = paid ? Colors.green : waiting > 0 ? Colors.orange : Colors.red;
    return _card(
      icon: paid ? Icons.check_circle : Icons.receipt_long_outlined,
      color: tone,
      borderColor: !paid && waiting <= 0 ? Colors.red : null,
      title: '${tr(context, 'Maintenance')} · ${billMonth(context, b['billingPeriod'] as String?)}',
      children: [
        if (paid)
          Text('${tr(context, 'Paid')} ✓ ${rupees(b['totalPaise'])}', style: const TextStyle(color: Colors.green, fontSize: 20, fontWeight: FontWeight.bold))
        else ...[
          Text('${tr(context, 'Due')} ${rupees(payable)}', style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: tone.shade800)),
          const SizedBox(height: 2),
          Text('${tr(context, 'Last date')}: ${shortDate(b['dueDate'] as String?)}'),
          if (waiting > 0) ...[
            const SizedBox(height: 6),
            Text('⏳ ${tr(context, 'Waiting for the office to verify your payment')}', style: const TextStyle(color: Colors.orange, fontWeight: FontWeight.w600)),
          ],
          if (waiting == 0) ...[
            const SizedBox(height: 8),
            Text(tr(context, 'Please pay at the society office.'), style: TextStyle(color: tone.shade800, fontWeight: FontWeight.w600)),
          ],
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: refresh,
      child: ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        for (final v in waitingVisitors) _visitorCard(v),
        Card(margin: const EdgeInsets.fromLTRB(12, 10, 12, 0), child: ListTile(leading: const CircleAvatar(child: Icon(Icons.qr_code_2)), title: const Text('+ Pre-Approve Guest', style: TextStyle(fontWeight: FontWeight.bold)), subtitle: const Text('Create a QR pass for an expected visitor'), trailing: const Icon(Icons.chevron_right), onTap: _createGuestPass)),
        _billCard(),
        _card(icon: Icons.menu_book_outlined, color: const Color(0xFF244E9A), title: 'Society Rules & Documents', children: [
          const Text('View parking, maintenance, gate security and other society guidelines.'),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: OutlinedButton.icon(
            onPressed: () => openResidentPage(context, 'Society Rules & Documents', RulesScreen(membership: widget.membership)),
            icon: const Icon(Icons.arrow_forward), label: const Text('View Rules'),
          )),
        ]),
      ]),
    );
  }
}

/// Resident and Society Admin More: one canonical entry per feature.
class ResidentMoreScreen extends StatelessWidget {
  const ResidentMoreScreen({super.key, required this.membership});
  final Membership membership;
  bool get isAdmin => membership.role == 'society_admin';
  bool get isSuperAdmin => membership.role.toUpperCase() == 'SUPER_ADMIN';

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String subtitle, Widget screen) => Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
          child: Icon(icon, color: Theme.of(context).colorScheme.primary),
        ),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => openResidentPage(context, title, screen),
      ),
    );
    return ListView(padding: const EdgeInsets.only(top: 4, bottom: 16), children: [
      tile(Icons.directions_car_outlined, 'Vehicles', 'Society-wide vehicle directory', VehiclesScreen(membership: membership)),
      tile(Icons.account_balance_wallet_outlined, 'Accounts', 'Income vs Expense summary', const SocietyAccountsScreen()),
      tile(Icons.event_available_outlined, 'Amenity Booking', 'Common plot & club house booking', AmenityBookingsScreen(membership: membership)),
      if (isSuperAdmin) Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: ListTile(
          leading: const Icon(Icons.info_outline),
          title: const Text('App information', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('DigiNest version, commit hash and build details'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showDigiNestAbout(context),
        ),
      ),
      if (isAdmin) ...[
        const Padding(padding: EdgeInsets.fromLTRB(16, 20, 16, 4), child: Text('Settings', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15))),
        tile(Icons.account_balance_outlined, 'UPI settings', 'Society payment details', const UpiSettingsScreen()),
      ],
    ]);
  }
}

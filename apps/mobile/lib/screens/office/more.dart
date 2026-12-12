import 'package:flutter/material.dart';
import '../about.dart';
import '../../localization.dart';

import '../../api.dart';
import '../../widgets.dart';
import '../vehicles.dart';
import 'office_widgets.dart';
import 'accounts.dart';
import '../amenity_bookings.dart';
import '../society_settings.dart';
import '../rules.dart';


/// Office More tab: one canonical entry per feature.
class OfficeMoreScreen extends StatelessWidget {
  const OfficeMoreScreen({super.key, required this.membership});
  final Membership membership;
  bool get isAdmin => membership.role == 'society_admin';
  bool get isSuperAdmin => membership.role.toUpperCase() == 'SUPER_ADMIN';

  void open(BuildContext context, String title, Widget screen) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => Scaffold(appBar: AppBar(title: Text(title)), body: screen)));
  }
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
        title: Text(tr(context, title), style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(tr(context, subtitle)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => open(context, tr(context, title), screen),
      ),
    );
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      tile(Icons.directions_car_outlined, 'Vehicles', 'Society-wide vehicle directory', VehiclesScreen(membership: membership)),
      tile(Icons.account_balance_wallet_outlined, 'Accounts', 'Income vs Expense summary', const SocietyAccountsScreen()),
      tile(Icons.event_available_outlined, 'Amenity Booking', 'Common plot & club house booking', AmenityBookingsScreen(membership: membership)),
      tile(Icons.menu_book_outlined, 'Society Rules & Documents', 'Parking, maintenance, gate security and other guidelines', RulesScreen(membership: membership)),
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
        Padding(padding: const EdgeInsets.fromLTRB(16, 20, 16, 4), child: Text(tr(context, 'Settings'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
        tile(Icons.apartment_outlined, 'Society Profile', 'Edit society name and unit type', const SocietyProfileScreen()),
        tile(Icons.account_balance_outlined, 'UPI settings', 'Society payment details', const UpiSettingsScreen()),
        tile(Icons.workspace_premium_outlined, 'Subscription', 'Annual plan status & validity', const SocietySubscriptionScreen()),
      ],
    ]);
  }
}

// ───────────────────────── Notices ─────────────────────────

class NoticesManageScreen extends StatefulWidget {
  const NoticesManageScreen({super.key});
  @override
  State<NoticesManageScreen> createState() => _NoticesManageScreenState();
}

class _NoticesManageScreenState extends State<NoticesManageScreen> {
  final listKey = GlobalKey<LoadingListState>();

  String state(Map<String, dynamic> n) {
    if (n['publishedAt'] == null) return 'Draft';
    final until = DateTime.tryParse('${n['expiresAt']}');
    if (until != null && until.isBefore(DateTime.now())) return 'Ended';
    return 'Live';
  }

  Future<void> post() async {
    final title = TextEditingController();
    final body = TextEditingController();
    try {
    var priority = 'normal';
    DateTime? until;
    final go = await showFormSheet<bool>(context, title: 'New notice', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: title, maxLength: 180, decoration: box('Title', hint: 'e.g. Water off tomorrow 10–2')),
        TextField(controller: body, maxLines: 5, minLines: 3, decoration: box('Message')),
        fieldGap,
        Wrap(spacing: 8, children: [
          for (final p in const {'normal': 'Normal', 'important': 'Important', 'emergency': 'Emergency'}.entries)
            ChoiceChip(label: Text(p.value), selected: priority == p.key, onSelected: (_) => setSheet(() => priority = p.key)),
        ]),
        fieldGap,
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text(until == null ? 'Show until: always' : 'Show until: ${isoDay(until!)}'),
          onPressed: () async {
            final now = DateTime.now();
            final picked = await showDatePicker(context: ctx, initialDate: now.add(const Duration(days: 7)), firstDate: now, lastDate: DateTime(now.year + 2));
            if (ctx.mounted) setSheet(() => until = picked);
          },
        ),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Publish to all members')),
      ],
    ));
    if (go != true || !mounted) return;
    if (title.text.trim().isEmpty || body.text.trim().isEmpty) {
      showMessage(context, 'Write a title and a message');
      return;
    }
    final end = until;
    final ok = await attempt(context, () => Api.instance.post('/society/notices', {
      'title': title.text.trim(), 'body': body.text.trim(), 'priority': priority, 'publish': true,
      'expiresAt': end == null ? null : DateTime(end.year, end.month, end.day, 23, 59, 59).toUtc().toIso8601String(),
    }), success: 'Notice published.');
    listKey.currentState?.refresh();
    if (!ok || !mounted) return;
    final message = noticeMessage({'title': title.text.trim(), 'body': body.text.trim(), 'priority': priority});
    final share = await confirm(context, 'Also post it in the society WhatsApp group?', yes: 'Open WhatsApp');
    if (share && mounted) await shareToWhatsApp(context, message);
    } finally {
      disposeLater([title, body]);
    }
  }

  String noticeMessage(Map<String, dynamic> n) {
    final icon = n['priority'] == 'emergency' ? '🚨' : n['priority'] == 'important' ? '📌' : '📢';
    return '$icon *${n['title']}*\n\n${n['body']}\n\n— Society office (also in the DigiNest app)';
  }

  Future<void> withdraw(Map<String, dynamic> n) async {
    if (!await confirm(context, 'Remove this notice?', body: jsonText(n['title']))) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.patch('/society/notices/${n['noticeId']}/withdraw'), success: 'Notice removed.');
    listKey.currentState?.refresh();
  }

  Future<void> publish(Map<String, dynamic> n) async {
    await attempt(context, () => Api.instance.patch('/society/notices/${n['noticeId']}/publish'), success: 'Notice published.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LoadingList(
        key: listKey,
        load: () async => jsonItems(await Api.instance.get('/society/notices?includeAll=true&pageSize=100')),
        empty: 'No notices yet. Tap + to post one.',
        itemBuilder: (context, n, refresh) {
          final s = state(n);
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(jsonText(n['title']) ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                  Text(s, style: TextStyle(color: s == 'Live' ? Colors.green.shade700 : Colors.blueGrey)),
                ]),
                const SizedBox(height: 4),
                Text(jsonText(n['body']) ?? ''),
                const SizedBox(height: 4),
                Text('${n['priority']} · ${shortDateTime(jsonText(n['publishedAt'] ?? n['createdAt']))}', style: Theme.of(context).textTheme.bodySmall),
                Wrap(spacing: 4, children: [
                  if (s == 'Live') WhatsAppShareButton(compact: true, label: 'WhatsApp group', text: () => noticeMessage(n)),
                  if (s == 'Draft') TextButton(onPressed: () => publish(n), child: const Text('Publish')),
                  if (s != 'Ended') TextButton(onPressed: () => withdraw(n), child: const Text('Remove')),
                ]),
              ]),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(heroTag: 'notice-fab', onPressed: post, icon: const Icon(Icons.add), label: const Text('New notice')),
    );
  }
}

// ───────────────────────── Accounts ─────────────────────────

const expenseCategories = ['Electricity', 'Water', 'Security', 'Housekeeping', 'Lift maintenance', 'Repairs', 'Garden', 'Office', 'Other'];

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});
  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  Map<String, dynamic>? summary;
  List<dynamic> expenses = [];
  String? error;
  bool loading = true;

  String get from => '${isoMonth(month)}-01';
  String get to => isoDay(DateTime(month.year, month.month + 1, 0));

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    if (!mounted) return;
    setState(() => loading = true);
    try {
      final s = jsonMap(await Api.instance.get('/society/reports/summary?from=$from&to=$to'));
      final e = jsonMap(await Api.instance.get('/society/expenses?from=$from&to=$to&pageSize=100'));
      if (!mounted) return;
      setState(() { summary = Map<String, dynamic>.from(s); expenses = jsonItems(e); error = null; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = friendlyError(e); loading = false; });
    }
  }

  /// A wrong entry is cancelled (kept in the audit trail), not deleted.
  Future<void> cancelExpense(Map<String, dynamic> x) async {
    final reason = await askText(context, 'Cancel ${rupees(x['amountPaise'])} · ${x['category']}?', hint: 'Why? e.g. typed wrong amount, entered twice');
    if (reason == null || reason.trim().isEmpty || !mounted) return;
    await attempt(context, () => Api.instance.patch('/society/expenses/${x['expenseId']}/cancel', {'reason': reason.trim()}),
        success: 'Expense cancelled.');
    load();
  }

  Future<void> addExpense() async {
    final amount = TextEditingController();
    final description = TextEditingController();
    final vendor = TextEditingController();
    try {
    var category = expenseCategories.first;
    var date = DateTime.now();
    final go = await showFormSheet<bool>(context, title: 'Add expense', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 6, runSpacing: 4, children: [
          for (final c in expenseCategories) ChoiceChip(label: Text(c), selected: category == c, onSelected: (_) => setSheet(() => category = c)),
        ]),
        fieldGap,
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: box('Amount', prefix: '₹ ')),
        fieldGap,
        TextField(controller: description, decoration: box('What for', hint: 'e.g. November electricity bill')),
        fieldGap,
        TextField(controller: vendor, decoration: box('Paid to (optional)')),
        fieldGap,
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text('Date: ${isoDay(date)}'),
          onPressed: () async {
            final picked = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now());
            if (picked != null && ctx.mounted) setSheet(() => date = picked);
          },
        ),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save expense')),
      ],
    ));
    if (go != true || !mounted) return;
    final paise = toPaise(amount.text);
    if (paise == null || description.text.trim().isEmpty) {
      showMessage(context, 'Enter the amount and what it was for');
      return;
    }
    await attempt(context, () => Api.instance.post('/society/expenses', {
      'category': category, 'description': description.text.trim(), 'amountPaise': paise,
      'expenseDate': isoDay(date), 'vendorName': vendor.text.trim().isEmpty ? null : vendor.text.trim(),
    }), success: 'Expense saved.');
    load();
    } finally {
      disposeLater([amount, description, vendor]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final children = <Widget>[
      Row(children: [
        IconButton(onPressed: () { setState(() => month = DateTime(month.year, month.month - 1)); load(); }, icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text(monthLabelTr(context, month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge)),
        IconButton(onPressed: () { setState(() => month = DateTime(month.year, month.month + 1)); load(); }, icon: const Icon(Icons.chevron_right)),
      ]),
    ];
    if (loading) {
      children.add(const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())));
    } else if (error != null) {
      children.add(Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center)));
    } else {
      if (s != null) {
        final net = jsonNum(s['netPaise'], 0);
        children.add(StatGrid(children: [
          StatBox(label: 'Collected', value: rupees(s['collectedPaise']), color: Colors.green.shade50),
          StatBox(label: 'Expenses', value: rupees(s['expensePaise'])),
          StatBox(label: net < 0 ? 'Deficit' : 'Surplus', value: rupees(net.abs()), color: net < 0 ? Colors.red.shade50 : null),
          StatBox(label: 'Total dues (all months)', value: rupees(s['outstandingPaise']), note: '${s['unitsWithDues'] ?? 0} ${tr(context, 'flats')}', color: Colors.orange.shade50),
        ]));
      }
      children.add(SectionTitle('Expenses', trailing: Text('${expenses.length}')));
      if (expenses.isNotEmpty) {
        children.add(const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
            child: Text('Entered a wrong expense? Press and hold it to cancel.', style: TextStyle(color: Colors.black54, fontSize: 12))));
      }
      if (expenses.isEmpty) children.add(const Padding(padding: EdgeInsets.fromLTRB(16, 0, 16, 16), child: Text('No expenses this month.')));
      for (final raw in expenses) {
        final x = Map<String, dynamic>.from(raw as Map);
        children.add(ListTile(
          title: Text('${x['category']} · ${x['description']}'),
          subtitle: Text('${shortDate(jsonText(x['expenseDate']))}${x['vendorName'] != null ? ' · ${x['vendorName']}' : ''}'),
          trailing: Text(rupees(x['amountPaise']), style: const TextStyle(fontWeight: FontWeight.bold)),
          onLongPress: () => cancelExpense(x),
        ));
      }
    }
    return Scaffold(
      body: RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.only(bottom: 88), children: children)),
      floatingActionButton: FloatingActionButton.extended(heroTag: 'expense-fab', onPressed: addExpense, icon: const Icon(Icons.add), label: const Text('Add expense')),
    );
  }
}

// ───────────────────────── Visitor log ─────────────────────────

class VisitorLogScreen extends StatefulWidget {
  const VisitorLogScreen({super.key});
  @override
  State<VisitorLogScreen> createState() => _VisitorLogScreenState();
}

class _VisitorLogScreenState extends State<VisitorLogScreen> {
  DateTime day = DateTime.now();

  @override
  Widget build(BuildContext context) {
    return LoadingList(
      key: ValueKey(isoDay(day)),
      load: () async => jsonItems(await Api.instance.get('/society/visitors?date=${isoDay(day)}&pageSize=100')),
      empty: 'No visitors on this day.',
      header: Row(children: [
        IconButton(onPressed: () => setState(() => day = day.subtract(const Duration(days: 1))), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text(isoDay(day), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(onPressed: () => setState(() => day = day.add(const Duration(days: 1))), icon: const Icon(Icons.chevron_right)),
      ]),
      itemBuilder: (context, v, refresh) => ListTile(
        title: Text('${v['visitorName']} · ${v['visitorType'] ?? ''}'),
        subtitle: Text('Flat ${v['unitNumber'] ?? '—'} · in ${shortDateTime(jsonText(v['entryAt']))}${v['exitAt'] != null ? ' · out ${shortDateTime(jsonText(v['exitAt']))}' : ''}'),
        trailing: StatusChip(jsonText(v['approvalStatus']) ?? 'pending'),
      ),
    );
  }
}

// ───────────────────────── Charges ─────────────────────────

class ChargesScreen extends StatefulWidget {
  const ChargesScreen({super.key});
  @override
  State<ChargesScreen> createState() => _ChargesScreenState();
}

class _ChargesScreenState extends State<ChargesScreen> {
  final listKey = GlobalKey<LoadingListState>();

  /// New amount for the next bills; bills already created keep their amount.
  Future<bool> changeAmount(Map h) async {
    final perSqft = h['calculationMethod'] == 'per_sqft';
    final value = await askText(context, 'New amount for ${h['name']}',
        hint: perSqft ? 'Rupees per sq.ft. (now ${rupees(h['defaultAmountPaise'])})' : enUnit(context, 'Rupees per flat (now ${rupees(h['defaultAmountPaise'])})'),
        keyboard: const TextInputType.numberWithOptions(decimal: true));
    if (value == null || !mounted) return false;
    final paise = toPaise(value);
    if (paise == null) {
      showMessage(context, 'Enter a valid amount');
      return false;
    }
    return attempt(context, () => Api.instance.patch('/society/billing/charge-heads/${h['chargeHeadId']}', {'defaultAmountPaise': paise}),
        success: 'Updated. New bills will use ${rupees(paise)}; bills already made stay the same.');
  }

  Future<void> add() async {
    final name = TextEditingController(text: 'Maintenance');
    final amount = TextEditingController();
    try {
    var method = 'fixed';
    final go = await showFormSheet<bool>(context, title: 'Add a monthly charge', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: name, decoration: box('Name', hint: 'e.g. Maintenance, Sinking fund')),
        fieldGap,
        // Every flat pays the same amount, so there is no per-sq.ft. choice here.
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: box(method == 'per_sqft' ? 'Rupees per sq.ft.' : enUnit(context, 'Amount per flat'), prefix: '₹ ')),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Add charge')),
      ],
    ));
    if (go != true || !mounted) return;
    final paise = toPaise(amount.text);
    if (paise == null || name.text.trim().isEmpty) {
      showMessage(context, 'Enter a name and a valid amount');
      return;
    }
    await attempt(context, () => Api.instance.post('/society/billing/charge-heads', {
      'name': name.text.trim(), 'calculationMethod': method, 'defaultAmountPaise': paise,
    }), success: 'Charge added.');
    listKey.currentState?.refresh();
    } finally {
      disposeLater([name, amount]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LoadingList(
        key: listKey,
        load: () async => jsonItems(await Api.instance.get('/society/billing/charge-heads')),
        empty: 'No charges yet. Add "Maintenance" first, then create bills.',
        itemBuilder: (context, h, refresh) => ListTile(
          title: Text(jsonText(h['name']) ?? ''),
          subtitle: Text('${h['calculationMethod'] == 'per_sqft' ? '${rupees(h['defaultAmountPaise'])} per sq.ft.' : '${rupees(h['defaultAmountPaise'])} ${enUnit(context, 'per flat')}'} · tap to change'),
          onTap: () async {
            if (await changeAmount(h)) refresh();
          },
          trailing: Switch(
            value: h['isActive'] == true,
            onChanged: (on) async {
              await attempt(context, () => Api.instance.patch('/society/billing/charge-heads/${h['chargeHeadId']}', {'isActive': on}));
              refresh();
            },
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(heroTag: 'charge-fab', onPressed: add, icon: const Icon(Icons.add), label: const Text('Add charge')),
    );
  }
}

// ───────────────────────── UPI settings ─────────────────────────

class UpiSettingsScreen extends StatefulWidget {
  const UpiSettingsScreen({super.key});
  @override
  State<UpiSettingsScreen> createState() => _UpiSettingsScreenState();
}

class _UpiSettingsScreenState extends State<UpiSettingsScreen> {
  final upiId = TextEditingController();
  final payee = TextEditingController();
  bool loading = true;

  @override
  void dispose() {
    upiId.dispose();
    payee.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    Api.instance.get('/society/billing/upi-settings').then((s) {
      if (!mounted) return;
      final m = s as Map;
      setState(() { upiId.text = jsonText(m['upiId']) ?? ''; payee.text = jsonText(m['payeeName']) ?? ''; loading = false; });
    }).catchError((Object e) {
      if (mounted) { setState(() => loading = false); showMessage(context, e.toString()); }
    });
  }

  Future<void> save() async {
    if (!upiId.text.contains('@') || payee.text.trim().isEmpty) {
      showMessage(context, 'Enter the UPI ID (like name@bank) and the account holder name');
      return;
    }
    await attempt(context, () => Api.instance.patch('/society/billing/upi-settings', {'upiId': upiId.text.trim(), 'payeeName': payee.text.trim()}),
        success: 'Saved. Residents can now pay by UPI.');
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Residents pay maintenance straight to this UPI ID from GPay, PhonePe, Paytm or BHIM. No fees. You then check each payment in the Office tab.'),
      fieldGap,
      TextField(controller: upiId, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: box('Society UPI ID', hint: 'greenpark@sbi')),
      fieldGap,
      TextField(controller: payee, decoration: box('Account holder name', hint: 'Green Park Co-op Housing Society')),
      fieldGap,
      FilledButton(onPressed: save, child: const Text('Save')),
    ]);
  }
}

// ───────────────────────── Complaint settings ─────────────────────────

class ComplaintSettingsScreen extends StatefulWidget {
  const ComplaintSettingsScreen({super.key});
  @override
  State<ComplaintSettingsScreen> createState() => _ComplaintSettingsScreenState();
}

class _ComplaintSettingsScreenState extends State<ComplaintSettingsScreen> {
  bool? allow;
  int limit = 3;

  @override
  void initState() {
    super.initState();
    Api.instance.get('/society/complaints/settings').then((s) {
      final m = s as Map;
      if (mounted) setState(() { allow = m['allowAnonymous'] != false; limit = jsonNum(m['anonymousMonthlyLimit'], 3).toInt(); });
    }).catchError((Object e) {
      if (mounted) { setState(() => allow = true); showMessage(context, e.toString()); }
    });
  }

  Future<void> change(bool value) async {
    final ok = await attempt(context, () => Api.instance.patch('/society/complaints/settings', {'allowAnonymous': value}),
        success: value ? 'Anonymous complaints turned on' : 'Anonymous complaints turned off');
    if (ok && mounted) setState(() => allow = value);
  }

  @override
  Widget build(BuildContext context) {
    final a = allow;
    if (a == null) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: SwitchListTile(
        title: const Text('Allow anonymous complaints'),
        subtitle: Text(enUnit(context, 'Residents can hide their name, number and flat from everyone in the society.')),
        value: a,
        onChanged: change,
      )),
      const SizedBox(height: 12),
      Text('Safeguards', style: Theme.of(context).textTheme.titleMedium),
      const SizedBox(height: 6),
      Text('• One person can file at most $limit anonymous complaints in 30 days.\n'
          '• Only the committee sees complaints, never other residents.\n'
          '• Turn this off if it is being misused; complaints already filed stay anonymous.'),
    ]);
  }
}

import 'package:flutter/material.dart';
import '../../localization.dart';

import '../../api.dart';
import '../../widgets.dart';
import '../bills.dart';
import '../gate.dart';
import '../visitors.dart';
import 'office_widgets.dart';
import 'accounts.dart';
import '../polls.dart';
import '../about.dart';

/// Office "More" tab: notices, accounts, charges, UPI ID, visitor log, gate entry.
class OfficeMoreScreen extends StatelessWidget {
  const OfficeMoreScreen({super.key, required this.membership});
  final Membership membership;

  bool get isAdmin => membership.role == 'society_admin';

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
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(subtitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => open(context, title, screen),
          ),
        );
    return ListView(padding: const EdgeInsets.only(bottom: 16), children: [
      if (membership.unitNumber != null) ...[
        SectionTitle('${tr(context, 'My flat')} · ${membership.unitNumber}'),
        tile(Icons.receipt_long_outlined, tr(context, 'My bills'), tr(context, 'Pay your own maintenance'), BillsScreen(membership: membership, mine: true)),
        tile(Icons.door_front_door_outlined, tr(context, 'My visitors'), tr(context, 'Allow or deny visitors at your door'), const VisitorsScreen(mine: true)),
        SectionTitle(tr(context, 'Society')),
      ],
      tile(Icons.campaign_outlined, tr(context, 'Notices'), tr(context, 'Post news for all members'), const NoticesManageScreen()),
      tile(Icons.how_to_vote_outlined, tr(context, 'Voting & Polls'), tr(context, 'Vote on society decisions'), PollsScreen(membership: membership)),
      tile(Icons.account_balance_wallet_outlined, tr(context, 'Society Accounts'), tr(context, 'Income and Expenses'), const SocietyAccountsScreen()),
      tile(Icons.people_alt_outlined, tr(context, 'Visitor log'), tr(context, 'Who came to the society'), const VisitorLogScreen()),
      tile(Icons.shield_outlined, tr(context, 'Gate entry'), tr(context, 'Record a visitor yourself'), const GateScreen()),
      Card(
        margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          leading: Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.primary.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.info_outline, color: Theme.of(context).colorScheme.primary),
          ),
          title: const Text('App information', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('DigiNest version and build details'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => showDigiNestAbout(context),
        ),
      ),
      if (isAdmin) ...[
        SectionTitle(tr(context, 'Settings')),
        tile(Icons.request_quote_outlined, tr(context, 'Monthly charges'), tr(context, 'Maintenance and other charges'), const ChargesScreen()),
        tile(Icons.visibility_off_outlined, tr(context, 'Anonymous complaints'), tr(context, 'Allow residents to hide their name'), const ComplaintSettingsScreen()),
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
            setSheet(() => until = picked);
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
  }

  String noticeMessage(Map<String, dynamic> n) {
    final icon = n['priority'] == 'emergency' ? '🚨' : n['priority'] == 'important' ? '📌' : '📢';
    return '$icon *${n['title']}*\n\n${n['body']}\n\n— Society office (also in the DigiNest app)';
  }

  Future<void> withdraw(Map<String, dynamic> n) async {
    if (!await confirm(context, 'Remove this notice?', body: n['title'] as String?)) return;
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
        load: () async => ((await Api.instance.get('/society/notices?includeAll=true&pageSize=100')) as Map)['items'] as List,
        empty: 'No notices yet. Tap + to post one.',
        itemBuilder: (context, n, refresh) {
          final s = state(n);
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(n['title'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                  Text(s, style: TextStyle(color: s == 'Live' ? Colors.green.shade700 : Colors.blueGrey)),
                ]),
                const SizedBox(height: 4),
                Text(n['body'] as String? ?? ''),
                const SizedBox(height: 4),
                Text('${n['priority']} · ${shortDateTime((n['publishedAt'] ?? n['createdAt']) as String?)}', style: Theme.of(context).textTheme.bodySmall),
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
    setState(() => loading = true);
    try {
      final s = await Api.instance.get('/society/reports/summary?from=$from&to=$to') as Map;
      final e = await Api.instance.get('/society/expenses?from=$from&to=$to&pageSize=100') as Map;
      if (!mounted) return;
      setState(() { summary = Map<String, dynamic>.from(s); expenses = e['items'] as List? ?? []; error = null; loading = false; });
    } catch (e) {
      if (mounted) setState(() { error = e.toString(); loading = false; });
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
            if (picked != null) setSheet(() => date = picked);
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
        final net = (s['netPaise'] as num?) ?? 0;
        children.add(StatGrid(children: [
          StatBox(label: 'Collected', value: rupees(s['collectedPaise']), color: Colors.green.shade50),
          StatBox(label: 'Expenses', value: rupees(s['expensePaise'])),
          StatBox(label: net < 0 ? 'Deficit' : 'Surplus', value: rupees(net.abs()), color: net < 0 ? Colors.red.shade50 : null),
          StatBox(label: 'Total dues (all months)', value: rupees(s['outstandingPaise']), note: '${s['unitsWithDues'] ?? 0} flats', color: Colors.orange.shade50),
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
          subtitle: Text('${shortDate(x['expenseDate'] as String?)}${x['vendorName'] != null ? ' · ${x['vendorName']}' : ''}'),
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
      load: () async => ((await Api.instance.get('/society/visitors?date=${isoDay(day)}&pageSize=100')) as Map)['items'] as List,
      empty: 'No visitors on this day.',
      header: Row(children: [
        IconButton(onPressed: () => setState(() => day = day.subtract(const Duration(days: 1))), icon: const Icon(Icons.chevron_left)),
        Expanded(child: Text(isoDay(day), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleMedium)),
        IconButton(onPressed: () => setState(() => day = day.add(const Duration(days: 1))), icon: const Icon(Icons.chevron_right)),
      ]),
      itemBuilder: (context, v, refresh) => ListTile(
        title: Text('${v['visitorName']} · ${v['visitorType'] ?? ''}'),
        subtitle: Text('Flat ${v['unitNumber'] ?? '—'} · in ${shortDateTime(v['entryAt'] as String?)}${v['exitAt'] != null ? ' · out ${shortDateTime(v['exitAt'] as String?)}' : ''}'),
        trailing: StatusChip(v['approvalStatus'] as String? ?? 'pending'),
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
        hint: perSqft ? 'Rupees per sq.ft. (now ${rupees(h['defaultAmountPaise'])})' : 'Rupees per flat (now ${rupees(h['defaultAmountPaise'])})',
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
    var method = 'fixed';
    final go = await showFormSheet<bool>(context, title: 'Add a monthly charge', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: name, decoration: box('Name', hint: 'e.g. Maintenance, Sinking fund')),
        fieldGap,
        // Every flat pays the same amount, so there is no per-sq.ft. choice here.
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: box(method == 'per_sqft' ? 'Rupees per sq.ft.' : 'Amount per flat', prefix: '₹ ')),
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
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/billing/charge-heads')) as Map)['items'] as List,
        empty: 'No charges yet. Add "Maintenance" first, then create bills.',
        itemBuilder: (context, h, refresh) => ListTile(
          title: Text(h['name'] as String? ?? ''),
          subtitle: Text('${h['calculationMethod'] == 'per_sqft' ? '${rupees(h['defaultAmountPaise'])} per sq.ft.' : '${rupees(h['defaultAmountPaise'])} per flat'} · tap to change'),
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
  void initState() {
    super.initState();
    Api.instance.get('/society/billing/upi-settings').then((s) {
      if (!mounted) return;
      final m = s as Map;
      setState(() { upiId.text = (m['upiId'] as String?) ?? ''; payee.text = (m['payeeName'] as String?) ?? ''; loading = false; });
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
      if (mounted) setState(() { allow = m['allowAnonymous'] != false; limit = (m['anonymousMonthlyLimit'] as num?)?.toInt() ?? 3; });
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
        subtitle: const Text('Residents can hide their name, number and flat from everyone in the society.'),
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

import 'package:flutter/material.dart';

import '../../api.dart';
import '../../localization.dart';
import '../../widgets.dart';
import 'office_widgets.dart';

const _categories = ['Security', 'Housekeeping', 'Electricity', 'Water', 'Lift', 'Repairs', 'Garden', 'Office', 'Other'];

/// Simple society cashbook: flat-wise income and agency-wise expenses.
class SocietyAccountsScreen extends StatefulWidget {
  const SocietyAccountsScreen({super.key, this.initialTab = 0});
  final int initialTab;
  @override
  State<SocietyAccountsScreen> createState() => _SocietyAccountsScreenState();
}

class _SocietyAccountsScreenState extends State<SocietyAccountsScreen> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  late int selected = widget.initialTab;
  bool loading = true;
  String? error;
  Map<String, dynamic>? summary;
  List<dynamic> income = [];
  List<dynamic> expenses = [];

  String get from => '${isoMonth(month)}-01';
  String get to => isoDay(DateTime(month.year, month.month + 1, 0));

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    if (!mounted) return;
    setState(() { loading = true; error = null; });
    try {
      final results = await Future.wait([
        Api.instance.get('/society/reports/summary?from=$from&to=$to'),
        Api.instance.get('/society/reports/summary?from=2000-01-01&to=$to'),
        Api.instance.get('/society/billing/payments?status=verified&from=$from&to=$to&pageSize=100'),
        Api.instance.get('/society/expenses?from=$from&to=$to&pageSize=100'),
      ]);
      if (!mounted) return;
      setState(() {
        summary = jsonMap(results[0]);
        final cumulative = jsonMap(results[1]);
        summary!['closingBalancePaise'] = cumulative['netPaise'];
        income = jsonItems(results[2]);
        expenses = jsonItems(results[3]);
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() { error = friendlyError(e); loading = false; });
    }
  }

  Future<void> addExpense() async {
    final agency = TextEditingController();
    final description = TextEditingController();
    final amount = TextEditingController();
    final utr = TextEditingController();
    try {
    var category = _categories.first;
    var method = 'cash';
    var date = DateTime.now();
    final ok = await showFormSheet<bool>(context, title: 'Add Expense', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: agency, decoration: box('Agency / Vendor Name', hint: 'e.g. ABC Security Agency')),
        fieldGap,
        DropdownButtonFormField<String>(isExpanded: true, initialValue: category, decoration: box('Expense Category'),
          items: [for (final c in _categories) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: (v) { if (v != null) setSheet(() => category = v); }),
        fieldGap,
        TextField(controller: description, decoration: box('Description', hint: 'e.g. Monthly watchman charges')),
        fieldGap,
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: box('Amount', prefix: '₹ ')),
        fieldGap,
        Wrap(spacing: 8, children: [
          ChoiceChip(label: const Text('Cash'), selected: method == 'cash', onSelected: (_) => setSheet(() => method = 'cash')),
          ChoiceChip(label: const Text('UPI'), selected: method == 'upi', onSelected: (_) => setSheet(() => method = 'upi')),
        ]),
        if (method == 'upi') ...[
          fieldGap,
          TextField(controller: utr, decoration: box('UPI Transaction ID / UTR'),),
        ],
        fieldGap,
        OutlinedButton.icon(icon: const Icon(Icons.event), label: Text('Date: ${isoDay(date)}'),
          onPressed: () async {
            final picked = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2020), lastDate: DateTime.now());
            if (picked != null && ctx.mounted) setSheet(() => date = picked);
          }),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save Expense')),
      ],
    ));
    if (ok != true || !mounted) return;
    final paise = toPaise(amount.text);
    if (agency.text.trim().isEmpty || description.text.trim().isEmpty || paise == null || (method == 'upi' && utr.text.trim().isEmpty)) {
      showMessage(context, 'Enter agency, description, valid amount and UTR for UPI');
      return;
    }
    await attempt(context, () => Api.instance.post('/society/expenses', {
      'vendorName': agency.text.trim(), 'category': category, 'description': description.text.trim(),
      'amountPaise': paise, 'expenseDate': isoDay(date), 'paymentMethod': method,
      'utrReference': utr.text.trim().isEmpty ? null : utr.text.trim(),
    }), success: 'Expense saved.');
    load();
    } finally {
      disposeLater([agency, description, amount, utr]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = summary;
    final incomeTotal = jsonNum(s?['collectedPaise'], 0);
    final expenseTotal = jsonNum(s?['expensePaise'], 0);
    final balance = jsonNum(s?['closingBalancePaise'], 0);
    return Scaffold(
      floatingActionButton: selected == 1
        ? FloatingActionButton.extended(heroTag: 'society-expense-add', onPressed: addExpense, icon: const Icon(Icons.add), label: const Text('Add Expense'))
        : null,
      body: RefreshIndicator(onRefresh: load, child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
        Row(children: [
          IconButton(onPressed: () { setState(() => month = DateTime(month.year, month.month - 1)); load(); }, icon: const Icon(Icons.chevron_left)),
          Expanded(child: Text(monthLabelTr(context, month), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge)),
          IconButton(onPressed: () { setState(() => month = DateTime(month.year, month.month + 1)); load(); }, icon: const Icon(Icons.chevron_right)),
        ]),
        if (s != null) Card(child: Padding(padding: const EdgeInsets.all(14), child: Column(children: [
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Total Income'), Text(rupees(incomeTotal), style: const TextStyle(fontWeight: FontWeight.bold))]),
          const SizedBox(height: 8),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [const Text('Total Expenses'), Text(rupees(expenseTotal), style: const TextStyle(fontWeight: FontWeight.bold))]),
          const Divider(height: 20),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            const Text('Closing Balance', style: TextStyle(fontWeight: FontWeight.bold)),
            Text(rupees(balance), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 20, color: balance < 0 ? Colors.red : Colors.green)),
          ]),
        ]))),
        SegmentedButton<int>(segments: const [
          ButtonSegment(value: 0, label: Text('Income'), icon: Icon(Icons.call_received)),
          ButtonSegment(value: 1, label: Text('Expenses'), icon: Icon(Icons.call_made)),
        ], selected: {selected}, onSelectionChanged: (v) => setState(() => selected = v.first)),
        const SizedBox(height: 8),
        if (loading) const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else if (error != null) Padding(padding: const EdgeInsets.all(20), child: Text(error!, textAlign: TextAlign.center))
        else if (selected == 0) ...[
          Text(tr(context, 'Flat-wise Income'), style: Theme.of(context).textTheme.titleMedium),
          if (income.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No income entries for this month.')),
          for (final raw in income)
            Card(child: ListTile(
              title: Text('Flat ${raw['unitNumber'] ?? '—'} · ${rupees(raw['amountPaise'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${raw['method'] == 'upi' ? 'UPI' : 'Cash'} · ${raw['utrReference'] ?? 'No UTR'} · ${shortDateTime(jsonText(raw['receivedAt'] ?? raw['createdAt']))}'),
              trailing: const Icon(Icons.check_circle, color: Colors.green),
            )),
        ] else ...[
          Text('Agency-wise Expenses', style: Theme.of(context).textTheme.titleMedium),
          if (expenses.isEmpty) const Padding(padding: EdgeInsets.all(20), child: Text('No expenses for this month.')),
          for (final raw in expenses)
            Card(child: ListTile(
              title: Text('${raw['vendorName'] ?? 'Agency'} · ${rupees(raw['amountPaise'])}', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${raw['category']} · ${raw['description']}\n${raw['paymentMethod'] == 'upi' ? 'UPI' : 'Cash'} · ${raw['utrReference'] ?? 'No UTR'} · ${shortDate(jsonText(raw['expenseDate']))}'),
              isThreeLine: true,
            )),
        ],
      ])),
    );
  }
}

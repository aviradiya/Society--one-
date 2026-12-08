import 'package:flutter/material.dart';

import '../../api.dart';
import '../../localization.dart';
import '../../widgets.dart';
import 'office_widgets.dart';

/// This month's payments the society has to make, red until paid and green once paid.
///
/// No setup screen: the list is learnt from what was paid before.
/// - Monthly: anything paid last month (salaries, electricity…) is expected again this month.
/// - Yearly: anything paid around this time last year (fire safety, lift renewal…) that is not monthly.
/// Tapping a red row records the payment with last time's amount filled in.
class ExpenseChecklist extends StatefulWidget {
  const ExpenseChecklist({super.key});
  @override
  State<ExpenseChecklist> createState() => _ExpenseChecklistState();
}

class _Row {
  _Row(this.last, {required this.yearly});
  final Map<String, dynamic> last;
  final bool yearly;
  Map<String, dynamic>? paidNow;
}

class _ExpenseChecklistState extends State<ExpenseChecklist> {
  List<_Row>? rows;
  String? error;

  static String _key(Map e) => '${(e['vendorName'] ?? '').toString().trim().toLowerCase()}|${e['category']}';
  static String _day(dynamic iso) => '${iso ?? ''}'.length >= 10 ? '$iso'.substring(0, 10) : '$iso';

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

  Future<List<Map<String, dynamic>>> _expenses(DateTime from, DateTime to) async {
    final data = await Api.instance.get('/society/expenses?from=${isoDay(from)}&to=${isoDay(to)}&pageSize=100') as Map;
    return [for (final i in (data['items'] as List? ?? const [])) Map<String, dynamic>.from(i as Map)];
  }

  Future<void> load() async {
    final now = DateTime.now();
    final thisStart = DateTime(now.year, now.month);
    final thisEnd = DateTime(now.year, now.month + 1, 0);
    try {
      final results = await Future.wait([
        _expenses(thisStart, thisEnd),
        _expenses(DateTime(now.year, now.month - 1), DateTime(now.year, now.month, 0)),
        // Last year: this month and next month, so a renewal shows up a few weeks early.
        _expenses(DateTime(now.year - 1, now.month), DateTime(now.year - 1, now.month + 2, 0)),
      ]);
      final thisMonth = results[0], lastMonth = results[1], lastYear = results[2];
      final list = <String, _Row>{};
      for (final e in lastMonth) {
        list.putIfAbsent(_key(e), () => _Row(e, yearly: false));
      }
      for (final e in lastYear) {
        list.putIfAbsent(_key(e), () => _Row(e, yearly: true));
      }
      // Paid this month: turns its row green, or adds a green row for a one-off payment.
      for (final e in thisMonth) {
        final row = list.putIfAbsent(_key(e), () => _Row(e, yearly: false));
        row.paidNow ??= e;
      }
      final sorted = list.values.toList()
        ..sort((a, b) {
          if ((a.paidNow == null) != (b.paidNow == null)) return a.paidNow == null ? -1 : 1; // red first
          return '${a.last['vendorName']}'.compareTo('${b.last['vendorName']}');
        });
      if (mounted) setState(() { rows = sorted; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = e.toString());
    }
  }

  Future<void> pay(_Row row) async {
    final e = row.last;
    final amount = TextEditingController(text: (((e['amountPaise'] as num?) ?? 0) / 100).toStringAsFixed(0));
    final utr = TextEditingController();
    var method = 'cash';
    final ok = await showFormSheet<bool>(context, title: '${e['vendorName']}', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${tr(ctx, e['category'] as String? ?? '')} · ${e['description'] ?? ''}'),
        fieldGap,
        TextField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: box(tr(ctx, 'Amount'), prefix: '₹ ')),
        fieldGap,
        Wrap(spacing: 8, children: [
          ChoiceChip(label: Text(tr(ctx, 'Cash')), selected: method == 'cash', onSelected: (_) => setSheet(() => method = 'cash')),
          ChoiceChip(label: const Text('UPI'), selected: method == 'upi', onSelected: (_) => setSheet(() => method = 'upi')),
        ]),
        if (method == 'upi') ...[fieldGap, TextField(controller: utr, decoration: box(tr(ctx, 'UTR / reference')))],
        fieldGap,
        FilledButton.icon(
          style: FilledButton.styleFrom(backgroundColor: Colors.green, minimumSize: const Size.fromHeight(48)),
          onPressed: () => Navigator.pop(ctx, true),
          icon: const Icon(Icons.check),
          label: Text(tr(ctx, 'Mark as paid')),
        ),
      ],
    ));
    if (ok != true || !mounted) return;
    final paise = toPaise(amount.text);
    if (paise == null) {
      showMessage(context, tr(context, 'Enter a valid amount'));
      return;
    }
    if (method == 'upi' && utr.text.trim().isEmpty) {
      showMessage(context, tr(context, 'UTR / reference is needed for UPI and bank transfer'));
      return;
    }
    final saved = await attempt(context, () => Api.instance.post('/society/expenses', {
          'vendorName': e['vendorName'], 'category': e['category'], 'description': e['description'] ?? e['category'],
          'amountPaise': paise, 'expenseDate': isoDay(DateTime.now()), 'paymentMethod': method,
          'utrReference': utr.text.trim().isEmpty ? null : utr.text.trim(),
        }));
    if (saved) dataChanged.value++;
  }

  @override
  Widget build(BuildContext context) {
    final list = rows;
    final children = <Widget>[SectionTitle(tr(context, 'Payments this month'))];
    if (error != null) {
      children.add(Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 8), child: Text(error!)));
    } else if (list == null) {
      children.add(const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())));
    } else if (list.isEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: Text(tr(context, 'Add salaries, electricity and other payments in More → Society Accounts. From next month they will appear here by themselves.')),
      ));
    } else {
      for (final row in list) {
        final paid = row.paidNow != null;
        final e = row.paidNow ?? row.last;
        final color = paid ? Colors.green : Colors.red;
        children.add(Card(
          margin: const EdgeInsets.fromLTRB(12, 6, 12, 0),
          color: color.shade50,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: color.shade300, width: 1.5)),
          child: ListTile(
            onTap: paid ? null : () => pay(row),
            leading: Icon(paid ? Icons.check_circle : Icons.error, color: color.shade700, size: 30),
            title: Text('${e['vendorName']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text([
              tr(context, e['category'] as String? ?? ''),
              if (row.yearly) tr(context, 'Yearly'),
              if (paid) shortDate('${_day(e['expenseDate'])}T12:00:00') else '${tr(context, 'Last time')} ${shortDate('${_day(row.last['expenseDate'])}T12:00:00')}',
            ].where((t) => t.isNotEmpty).join(' · ')),
            trailing: Text(rupees(e['amountPaise']), style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16, color: color.shade800)),
          ),
        ));
      }
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }
}

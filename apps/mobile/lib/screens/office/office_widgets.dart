import 'package:flutter/material.dart';

/// Shared helpers for the Society Office (admin / committee) screens.

String two(int n) => n.toString().padLeft(2, '0');

/// "2026-12-04" for a date.
String isoDay(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// "2026-12" for a month.
String isoMonth(DateTime d) => '${d.year}-${two(d.month)}';

const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthLabel(DateTime d) => '${monthNames[d.month - 1]} ${d.year}';

/// "1500" or "1500.50" → paise. Null when not a valid amount above zero.
int? toPaise(String text) {
  final clean = text.replaceAll(',', '').replaceAll('₹', '').trim();
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(clean)) return null;
  final paise = (double.parse(clean) * 100).round();
  return paise > 0 ? paise : null;
}

/// "9876543210" / "+91 98765 43210" → "+919876543210". Null when not a valid mobile number.
String? toE164(String text) {
  var digits = text.replaceAll(RegExp(r'[^0-9+]'), '');
  if (RegExp(r'^[6-9]\d{9}$').hasMatch(digits)) digits = '+91$digits';
  if (RegExp(r'^91[6-9]\d{9}$').hasMatch(digits)) digits = '+$digits';
  return RegExp(r'^\+[1-9]\d{7,14}$').hasMatch(digits) ? digits : null;
}

Future<bool> confirm(BuildContext context, String title, {String? body, String yes = 'Yes'}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: body == null ? null : Text(body),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('No')),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(yes)),
      ],
    ),
  );
  return ok == true;
}

/// Section heading inside a list.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});
  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 18, 12, 6),
      child: Row(children: [
        Expanded(child: Text(text, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
        if (trailing != null) trailing!,
      ]),
    );
  }
}

/// Small number box used on the office dashboard.
class StatBox extends StatelessWidget {
  const StatBox({super.key, required this.label, required this.value, this.note, this.color});
  final String label;
  final String value;
  final String? note;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
          if (note != null) Text(note!, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
  }
}

/// Two-column grid of [StatBox]es that works on small phones.
class StatGrid extends StatelessWidget {
  const StatGrid({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < children.length; i += 2) {
      rows.add(Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: children[i]),
          const SizedBox(width: 8),
          Expanded(child: i + 1 < children.length ? children[i + 1] : const SizedBox()),
        ]),
      ));
    }
    return Padding(padding: const EdgeInsets.symmetric(horizontal: 12), child: Column(children: rows));
  }
}

/// Bottom sheet with a form; returns when closed.
Future<T?> showFormSheet<T>(BuildContext context, {required String title, required Widget Function(BuildContext, StateSetter) builder}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 12),
            builder(ctx, setSheet),
          ]),
        ),
      ),
    ),
  );
}

const fieldGap = SizedBox(height: 12);

InputDecoration box(String label, {String? hint, String? prefix}) =>
    InputDecoration(labelText: label, hintText: hint, prefixText: prefix, border: const OutlineInputBorder());

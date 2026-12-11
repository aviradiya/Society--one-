import 'package:flutter/material.dart';
import '../../localization.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../theme.dart';

/// Shared helpers for the Society Office (admin / committee) screens.

String two(int n) => n.toString().padLeft(2, '0');

/// "2026-12-04" for a date.
String isoDay(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';

/// "2026-12" for a month.
String isoMonth(DateTime d) => '${d.year}-${two(d.month)}';

const monthNames = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
String monthLabel(DateTime d) => '${monthNames[d.month - 1]} ${d.year}';
String monthLabelTr(BuildContext c, DateTime d) => '${tr(c, monthNames[d.month - 1])} ${d.year}';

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

/// Small number box used on the office dashboard: coloured icon, label and amount.
class StatBox extends StatelessWidget {
  const StatBox({super.key, required this.label, required this.value, this.note, this.color, this.icon = Icons.insights, this.accent = brandBlue});
  final String label;
  final String value;
  final String? note;
  final Color? color;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Card(
      color: color,
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: accent.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, color: accent, size: 20),
          ),
          const SizedBox(height: 10),
          Text(label, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: textMuted, fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft,
              child: Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: textStrong))),
          if (note != null) Text(note!, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: textMuted)),
        ]),
      ),
    );
  }
}

/// Gradient banner at the top of office screens.
class OfficeBanner extends StatelessWidget {
  const OfficeBanner({super.key, required this.title, required this.subtitle, this.icon = Icons.dashboard_rounded});
  final String title;
  final String subtitle;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        gradient: brandGradient,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [BoxShadow(color: Color(0x330B3B2E), blurRadius: 18, offset: Offset(0, 8))],
      ),
      child: Row(children: [
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (title.isNotEmpty) ...[
            Text(title, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
          ],
          Text(subtitle, style: TextStyle(color: Colors.white.withValues(alpha: 0.85))),
        ])),
        Icon(icon, color: Colors.white.withValues(alpha: 0.9), size: 40),
      ]),
    );
  }
}

String greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : h < 17 ? 'Good afternoon' : 'Good evening';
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
        // Keyboard height + system navigation bar, so the submit button is never hidden.
        padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).viewPadding.bottom + 16),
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

/// Flat numbers for a building: wing "A", floors 1–3, 2 per floor → A-101, A-102, A-201 …
/// Floor 0 is the ground floor: A-G01, A-G02.
List<String> generateFlatNumbers({required String wing, required int fromFloor, required int toFloor, required int perFloor}) {
  final prefix = wing.trim().isEmpty ? '' : '${wing.trim().toUpperCase()}-';
  final out = <String>[];
  for (var f = fromFloor; f <= toFloor; f++) {
    for (var n = 1; n <= perFloor; n++) {
      out.add(f == 0 ? '${prefix}G${two(n)}' : '$prefix$f${two(n)}');
    }
  }
  return out;
}

/// "A-101, A-102\nShop 1" → ["A-101", "A-102", "Shop 1"] (commas or new lines, blanks removed, no repeats).
List<String> parseFlatList(String text) {
  final seen = <String>{};
  final out = <String>[];
  for (final part in text.split(RegExp(r'[,\n;]'))) {
    final v = part.trim();
    if (v.isEmpty || !seen.add(v.toUpperCase())) continue;
    out.add(v);
  }
  return out;
}

/// Floor number from a generated flat number ("A-1204" → 12, "A-G01" → 0); null when unknown.
int? floorOf(String flat) {
  final m = RegExp(r'(G|\d+)(\d{2})$').firstMatch(flat);
  if (m == null) return null;
  return m.group(1) == 'G' ? 0 : int.tryParse(m.group(1)!);
}

/// Opens WhatsApp with [text] ready to send; the user picks the society group (or any chat).
/// If WhatsApp is not installed, the text is copied so it can be pasted anywhere.
Future<void> shareToWhatsApp(BuildContext context, String text) async {
  final uri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(text)}');
  final opened = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
  if (!opened) {
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('WhatsApp not found. Message copied — paste it in your society group.')));
    }
  }
}

/// Green "Share to WhatsApp group" button.
class WhatsAppShareButton extends StatelessWidget {
  const WhatsAppShareButton({super.key, required this.text, this.label = 'Share in WhatsApp group', this.compact = false});
  final String Function() text;
  final String label;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = TextButton.styleFrom(foregroundColor: const Color(0xFF128C4A));
    return compact
        ? TextButton.icon(style: style, onPressed: () => shareToWhatsApp(context, text()), icon: const Icon(Icons.share, size: 18), label: Text(label))
        : OutlinedButton.icon(
            style: OutlinedButton.styleFrom(foregroundColor: const Color(0xFF128C4A), side: const BorderSide(color: Color(0xFF25D366))),
            onPressed: () => shareToWhatsApp(context, text()),
            icon: const Icon(Icons.share),
            // One line even with big phone fonts: shrink the text instead of wrapping it.
            label: FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
          );
  }
}

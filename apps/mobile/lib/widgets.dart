import 'package:flutter/material.dart';
import 'localization.dart';

import 'api.dart';
import 'theme.dart';

void showMessage(BuildContext context, String text) {
  // Inside a bottom sheet the snack bar appears behind the sheet, so a missing field
  // ("Enter a 10-digit mobile number") looked like the button did nothing. Show a small box instead.
  if (ModalRoute.of(context) is ModalBottomSheetRoute) {
    showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      content: Text(text),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
    ));
    return;
  }
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
}

/// Text for an error shown to people: the server's or connection message for [ApiException],
/// a plain retry hint for anything unexpected (never a Dart type error or stack text).
String friendlyError(Object error) {
  // Server texts say "flat"; show the society's own word (Bungalow, House …) instead.
  if (error is ApiException) return applyUnitLabel(error.message, 'en', societyUnitLabel.value);
  return 'Something went wrong. Please try again.';
}

/// Error text with a "Try again" button, used when a screen could not load.
class ErrorRetry extends StatelessWidget {
  const ErrorRetry({super.key, required this.message, required this.onRetry});
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.cloud_off_outlined, size: 40, color: Colors.black45),
        const SizedBox(height: 10),
        Text(message, textAlign: TextAlign.center),
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: Text(tr(context, 'Try again'))),
      ]),
    );
  }
}

/// Runs an action, shows any error as a message, and returns true on success.
Future<bool> attempt(BuildContext context, Future<void> Function() work, {String? success}) async {
  try {
    await work();
    if (success != null && context.mounted) showMessage(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showMessage(context, friendlyError(e));
    return false;
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip(this.status, {super.key});
  final String status;

  @override
  Widget build(BuildContext context) {
    const good = {'resolved', 'closed', 'approved', 'paid', 'verified'};
    const bad = {'rejected', 'overdue', 'failed', 'void'};
    final color = good.contains(status) ? Colors.green : bad.contains(status) ? Colors.red : Colors.blueGrey;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
      child: Text(tr(context, statusLabels[status] ?? status), style: TextStyle(color: color.shade800, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

/// A list screen that loads from the API and supports pull-to-refresh.
/// Space to keep free at the bottom of a sheet: the keyboard plus Android's navigation bar.
/// Without the navigation bar part, the last button sat under the system buttons and could not be tapped.
double sheetBottom(BuildContext context) {
  final media = MediaQuery.of(context);
  return media.viewInsets.bottom + media.viewPadding.bottom;
}

/// Bumped when a push notification arrives, so open lists reload by themselves.
final dataChanged = ValueNotifier<int>(0);

class LoadingList extends StatefulWidget {
  const LoadingList({super.key, required this.load, required this.itemBuilder, required this.empty, this.header});
  final Future<List<dynamic>> Function() load;
  final Widget Function(BuildContext, Map<String, dynamic>, VoidCallback refresh) itemBuilder;
  final String empty;
  final Widget? header;

  @override
  State<LoadingList> createState() => LoadingListState();
}

class LoadingListState extends State<LoadingList> {
  List<dynamic>? items;
  String? error;

  @override
  void initState() {
    super.initState();
    dataChanged.addListener(refresh);
    refresh();
  }

  @override
  void dispose() {
    dataChanged.removeListener(refresh);
    super.dispose();
  }

  Future<void> refresh() async {
    try {
      final data = await widget.load();
      if (mounted) setState(() { items = data; error = null; });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (widget.header != null) children.add(widget.header!);
    if (error != null) {
      children.add(ErrorRetry(message: error!, onRetry: refresh));
    } else if (items == null) {
      children.add(const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())));
    } else if (items!.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(32), child: Text(widget.empty, textAlign: TextAlign.center)));
    } else {
      for (final item in items!) {
        if (item is Map) children.add(widget.itemBuilder(context, Map<String, dynamic>.from(item), refresh));
      }
    }
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.only(bottom: 88), children: children));
  }
}

/// Disposes controllers that belonged to a dialog or bottom sheet once its closing animation
/// is over (disposing right away would break the TextFields that are still fading out).
void disposeLater(Iterable<ChangeNotifier> controllers) {
  final list = List<ChangeNotifier>.of(controllers);
  Future<void>.delayed(const Duration(milliseconds: 700), () {
    for (final c in list) {
      c.dispose();
    }
  });
}

/// Simple text-entry dialog. Returns null if cancelled.
Future<String?> askText(BuildContext context, String title, {String hint = '', TextInputType? keyboard, String initial = '', TextCapitalization capitalization = TextCapitalization.none}) async {
  final controller = TextEditingController(text: initial);
  try {
  return await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, keyboardType: keyboard, textCapitalization: capitalization, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('OK')),
      ],
    ),
  );
  } finally {
    disposeLater([controller]);
  }
}

/// Elevated white card with a coloured status bar down its left edge
/// (red = to pay, green = paid, orange = waiting, grey = cancelled).
class AccentCard extends StatelessWidget {
  const AccentCard({super.key, required this.accent, required this.child, this.margin = const EdgeInsets.fromLTRB(12, 8, 12, 0), this.onTap});
  final Color accent;
  final Widget child;
  final EdgeInsetsGeometry margin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: margin,
      decoration: elevatedCardDecoration(),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(18),
        child: Material(
          color: Colors.white,
          child: InkWell(
            onTap: onTap,
            // Stack (not IntrinsicHeight) so children such as QR codes that use LayoutBuilder still work.
            child: Stack(fit: StackFit.passthrough, children: [
              Padding(padding: const EdgeInsets.only(left: 5), child: child),
              Positioned(left: 0, top: 0, bottom: 0, width: 5, child: ColoredBox(color: accent)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// "gj 05 ad 1414" / "GJ05AD1414" → "GJ05AD 1414" (Indian number-plate layout, one line).
String formatPlate(String raw) {
  final compact = raw.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  final match = RegExp(r'^([A-Z]{2}\d{1,2}[A-Z]{0,3})(\d{1,4})$').firstMatch(compact);
  if (match == null) return compact.isEmpty ? raw.trim().toUpperCase() : compact;
  return '${match.group(1)} ${match.group(2)}';
}

/// Single-line licence-plate badge: white plate, dark border, bold monospace.
class PlateBadge extends StatelessWidget {
  const PlateBadge(this.number, {super.key, this.fontSize = 15});
  final String number;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: const Color(0xFF1E1A18), width: 1.6),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          formatPlate(number),
          maxLines: 1,
          softWrap: false,
          style: TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.w800, fontSize: fontSize, letterSpacing: 1.2, color: const Color(0xFF1E1A18)),
        ),
      ),
    );
  }
}

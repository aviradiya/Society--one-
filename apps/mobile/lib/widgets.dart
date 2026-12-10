import 'package:flutter/material.dart';
import 'localization.dart';

import 'api.dart';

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

/// Runs an action, shows any error as a message, and returns true on success.
Future<bool> attempt(BuildContext context, Future<void> Function() work, {String? success}) async {
  try {
    await work();
    if (success != null && context.mounted) showMessage(context, success);
    return true;
  } catch (e) {
    if (context.mounted) showMessage(context, e.toString());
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
      if (mounted) setState(() => error = e.toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    final children = <Widget>[];
    if (widget.header != null) children.add(widget.header!);
    if (error != null) {
      children.add(Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center)));
    } else if (items == null) {
      children.add(const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator())));
    } else if (items!.isEmpty) {
      children.add(Padding(padding: const EdgeInsets.all(32), child: Text(widget.empty, textAlign: TextAlign.center)));
    } else {
      for (final item in items!) {
        children.add(widget.itemBuilder(context, Map<String, dynamic>.from(item as Map), refresh));
      }
    }
    return RefreshIndicator(onRefresh: refresh, child: ListView(padding: const EdgeInsets.only(bottom: 88), children: children));
  }
}

/// Simple text-entry dialog. Returns null if cancelled.
Future<String?> askText(BuildContext context, String title, {String hint = '', TextInputType? keyboard}) {
  final controller = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(controller: controller, autofocus: true, keyboardType: keyboard, decoration: InputDecoration(hintText: hint)),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('OK')),
      ],
    ),
  );
}

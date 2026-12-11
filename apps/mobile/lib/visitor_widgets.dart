import 'package:flutter/material.dart';
import 'localization.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'widgets.dart';

const visitorTypeLabels = <String, String>{
  'guest': 'Guest', 'service': 'Service / worker', 'delivery': 'Delivery', 'cab': 'Cab', 'other': 'Other',
};

/// Loads a private visitor photo through the API (login required).
class VisitorPhoto extends StatelessWidget {
  const VisitorPhoto({super.key, required this.visitorId, this.size = 56});
  final String visitorId;
  final double size;

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      width: size, height: size,
      decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(size > 100 ? 16 : 8)),
      child: Icon(Icons.person, size: size * 0.5, color: Colors.grey),
    );
    return FutureBuilder<Map<String, String>>(
      future: Api.instance.authHeaders(),
      builder: (context, snap) {
        if (!snap.hasData) return placeholder;
        return ClipRRect(
          borderRadius: BorderRadius.circular(size > 100 ? 16 : 8),
          child: Image.network(
            Api.instance.url('/society/visitors/$visitorId/photo'),
            headers: snap.data, width: size, height: size, fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => placeholder,
          ),
        );
      },
    );
  }
}

/// Still waiting at the gate: not sent back by the guard and less than a day old.
/// (The server refuses to decide on the others.)
bool canDecide(Map v) {
  if (v['approvalStatus'] != 'pending' || v['exitAt'] != null) return false;
  final entry = DateTime.tryParse('${v['entryAt']}');
  return entry == null || DateTime.now().difference(entry.toLocal()) < const Duration(hours: 24);
}

/// The flat owner's approval screen: photo + name, mobile, work. Returns true if decided.
Future<bool> showVisitorApproval(BuildContext context, String visitorId) async {
  Map<String, dynamic> v;
  try {
    v = Map<String, dynamic>.from(jsonMap(await Api.instance.get('/society/visitors/$visitorId')));
  } catch (e) {
    if (context.mounted) showMessage(context, friendlyError(e));
    return false;
  }
  if (!context.mounted) return false;
  final pending = canDecide(v);
  final decided = await showModalBottomSheet<bool>(
    context: context, isScrollControlled: true, useSafeArea: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, sheetBottom(ctx) + 20),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr(ctx, 'Someone is at the gate'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 16),
        Center(child: v['hasPhoto'] == true ? VisitorPhoto(visitorId: visitorId, size: 220) : const Icon(Icons.person, size: 120, color: Colors.grey)),
        const SizedBox(height: 16),
        Text('${v['visitorName'] ?? ''}', textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.headlineSmall),
        const SizedBox(height: 8),
        _row(Icons.work_outline, '${v['visitorType'] != null ? tr(ctx, visitorTypeLabels[v['visitorType']] ?? '') : ''} · ${v['purpose'] ?? ''}'),
        if (v['phone'] != null)
          InkWell(
            onTap: () => Clipboard.setData(ClipboardData(text: '${v['phone']}')),
            child: _row(Icons.phone, '${v['phone']}  ${tr(ctx, '(copy)')}'),
          ),
        _row(Icons.home_outlined, '${tr(ctx, 'Flat')} ${v['unitNumber'] ?? ''}'),
        _row(Icons.schedule, shortDateTime(jsonText(v['entryAt']))),
        const SizedBox(height: 20),
        if (pending)
          Row(children: [
            Expanded(child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: Colors.red, padding: const EdgeInsets.all(14)),
              onPressed: () async {
                final ok = await attempt(ctx, () => Api.instance.patch('/society/visitors/$visitorId/decision', {'decision': 'rejected'}), success: tr(ctx, 'Denied. The guard has been told.'));
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              icon: const Icon(Icons.close), label: FittedBox(child: Text(tr(ctx, 'Deny'))),
            )),
            const SizedBox(width: 12),
            Expanded(child: FilledButton.icon(
              style: FilledButton.styleFrom(backgroundColor: Colors.green, padding: const EdgeInsets.all(14)),
              onPressed: () async {
                final ok = await attempt(ctx, () => Api.instance.patch('/society/visitors/$visitorId/decision', {'decision': 'approved'}), success: tr(ctx, 'Approved. The guard will let them in.'));
                if (ok && ctx.mounted) Navigator.pop(ctx, true);
              },
              icon: const Icon(Icons.check), label: FittedBox(child: Text(tr(ctx, 'Approve'))),
            )),
          ])
        else
          Center(child: StatusChip('${v['approvalStatus'] ?? 'pending'}')),
      ]),
    ),
  );
  return decided == true;
}

Widget _row(IconData icon, String text) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [Icon(icon, size: 20, color: Colors.grey.shade700), const SizedBox(width: 10), Expanded(child: Text(text, style: const TextStyle(fontSize: 16)))]),
    );

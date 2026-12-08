import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';
import '../localization.dart';

/// Resident: approve/reject visitors at the gate and create guest passes.
class VisitorsScreen extends StatefulWidget {
  const VisitorsScreen({super.key, this.mine = false});
  /// Only my own flat's visitors (used for office members who also live in a flat).
  final bool mine;
  @override
  State<VisitorsScreen> createState() => _VisitorsScreenState();
}

class _VisitorsScreenState extends State<VisitorsScreen> {
  final listKey = GlobalKey<LoadingListState>();

  Future<void> decide(String id, String decision) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/decision', {'decision': decision}),
        success: decision == 'approved' ? tr(context, 'Approved') : tr(context, 'Denied'));
    listKey.currentState?.refresh();
  }

  Future<void> createPass() async {
    await attempt(context, () async {
      final pass = await Api.instance.post('/society/visitors/passes', {'validHours': 24}) as Map;
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'Guest pass')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(tr(ctx, 'Send this code to your guest to show at the gate:')),
          const SizedBox(height: 16),
          SelectableText(pass['code'] as String, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, letterSpacing: 6)),
          const SizedBox(height: 8),
          Text('${tr(ctx, 'Valid until')} ${shortDateTime(pass['expiresAt'] as String?)} ${tr(ctx, '· one-time use')}', style: Theme.of(ctx).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: pass['code'] as String)), child: Text(tr(ctx, 'Copy'))),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'OK'))),
        ],
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/visitors?pageSize=50${widget.mine ? '&mine=true' : ''}')) as Map)['items'] as List,
        empty: tr(context, 'No visitors yet.'),
        itemBuilder: (context, v, refresh) {
          final pending = canDecide(v);
          final status = v['approvalStatus'] == 'pending' && !pending ? 'expired' : v['approvalStatus'] as String;
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            color: pending ? Colors.amber.shade50 : null,
            // Buttons go under the text: beside it they squeezed the name into one word per line.
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ListTile(
                leading: v['hasPhoto'] == true ? VisitorPhoto(visitorId: v['visitorId'] as String) : const CircleAvatar(child: Icon(Icons.person)),
                title: Text(v['visitorName'] as String),
                // Status goes under the text: beside it, it squeezed long names ("Chaturbh / ai").
                subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text([v['visitorType'] != null ? tr(context, visitorTypeLabels[v['visitorType']] ?? '') : null, v['purpose'], shortDateTime(v['entryAt'] as String?)].whereType<String>().join(' · ')),
                  if (!pending) ...[const SizedBox(height: 6), StatusChip(status)],
                ]),
                onTap: () async {
                  if (await showVisitorApproval(context, v['visitorId'] as String)) refresh();
                },
              ),
              if (pending)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Row(children: [
                    Expanded(child: OutlinedButton.icon(
                      onPressed: () => decide(v['visitorId'] as String, 'rejected'),
                      icon: const Icon(Icons.close, color: Colors.red), label: Text(tr(context, 'Deny'), style: const TextStyle(color: Colors.red)))),
                    const SizedBox(width: 12),
                    Expanded(child: FilledButton.icon(
                      style: FilledButton.styleFrom(backgroundColor: Colors.green),
                      onPressed: () => decide(v['visitorId'] as String, 'approved'),
                      icon: const Icon(Icons.check), label: Text(tr(context, 'Approve')))),
                  ]),
                ),
            ]),
          );
        },
      ),
      Positioned(right: 16, bottom: 16 + MediaQuery.paddingOf(context).bottom, child: FloatingActionButton.extended(onPressed: createPass, icon: const Icon(Icons.qr_code), label: Text(tr(context, 'Guest pass')))),
    ]);
  }
}

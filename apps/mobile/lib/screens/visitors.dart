import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../api.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';

/// Resident: approve/reject visitors at the gate and create guest passes.
class VisitorsScreen extends StatefulWidget {
  const VisitorsScreen({super.key});
  @override
  State<VisitorsScreen> createState() => _VisitorsScreenState();
}

class _VisitorsScreenState extends State<VisitorsScreen> {
  final listKey = GlobalKey<LoadingListState>();

  Future<void> decide(String id, String decision) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/decision', {'decision': decision}),
        success: decision == 'approved' ? 'મંજૂર કર્યું' : 'નામંજૂર કર્યું');
    listKey.currentState?.refresh();
  }

  Future<void> createPass() async {
    await attempt(context, () async {
      final pass = await Api.instance.post('/society/visitors/passes', {'validHours': 24}) as Map;
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('ગેસ્ટ પાસ'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          const Text('આ કોડ મહેમાનને મોકલો. ગેટ પર ગાર્ડને બતાવશે:'),
          const SizedBox(height: 16),
          SelectableText(pass['code'] as String, style: const TextStyle(fontSize: 36, fontWeight: FontWeight.bold, letterSpacing: 6)),
          const SizedBox(height: 8),
          Text('ચાલશે: ${shortDateTime(pass['expiresAt'] as String?)} સુધી, એક જ વાર', style: Theme.of(ctx).textTheme.bodySmall),
        ]),
        actions: [
          TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: pass['code'] as String)), child: const Text('Copy')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('બરાબર')),
        ],
      ));
    });
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/visitors?pageSize=50')) as Map)['items'] as List,
        empty: 'હજુ કોઈ મહેમાન આવ્યા નથી.',
        itemBuilder: (context, v, refresh) {
          final pending = v['approvalStatus'] == 'pending';
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            color: pending ? Colors.amber.shade50 : null,
            child: ListTile(
              leading: v['hasPhoto'] == true ? VisitorPhoto(visitorId: v['visitorId'] as String) : const CircleAvatar(child: Icon(Icons.person)),
              title: Text(v['visitorName'] as String),
              subtitle: Text([visitorTypeLabels[v['visitorType']], v['purpose'], shortDateTime(v['entryAt'] as String?)].whereType<String>().join(' · ')),
              onTap: () async {
                if (await showVisitorApproval(context, v['visitorId'] as String)) refresh();
              },
              trailing: pending
                  ? Row(mainAxisSize: MainAxisSize.min, children: [
                      IconButton(tooltip: 'નામંજૂર', icon: const Icon(Icons.close, color: Colors.red), onPressed: () => decide(v['visitorId'] as String, 'rejected')),
                      IconButton(tooltip: 'મંજૂર', icon: const Icon(Icons.check_circle, color: Colors.green), onPressed: () => decide(v['visitorId'] as String, 'approved')),
                    ])
                  : StatusChip(v['approvalStatus'] as String),
            ),
          );
        },
      ),
      Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(onPressed: createPass, icon: const Icon(Icons.qr_code), label: const Text('ગેસ્ટ પાસ'))),
    ]);
  }
}

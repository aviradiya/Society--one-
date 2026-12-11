import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import '../localization.dart';

class NoticesScreen extends StatelessWidget {
  const NoticesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return LoadingList(
      load: () async => ((await Api.instance.get('/society/notices?pageSize=50')) as Map)['items'] as List,
      empty: tr(context, 'No notices right now.'),
      header: const FlatNoticesHeader(),
      itemBuilder: (context, n, refresh) {
        final priority = n['priority'] as String? ?? 'normal';
        final color = priority == 'emergency' ? Colors.red : priority == 'important' ? Colors.orange : Colors.blueGrey;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: color.shade200)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${n['title'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 6),
              Text('${n['body'] ?? ''}'),
              const SizedBox(height: 8),
              Text('${n['createdByName'] ?? tr(context, 'Society office')} · ${shortDateTime(n['publishedAt'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        );
      },
    );
  }
}

/// Messages from the society office to this flat (e.g. after a neighbour complaint).
/// They never say who complained.
class FlatNoticesHeader extends StatelessWidget {
  const FlatNoticesHeader({super.key});

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<dynamic>(
      future: Api.instance.get('/society/complaints/flat-notices').catchError((_) => <String, dynamic>{'items': []}),
      builder: (context, snap) {
        final items = ((snap.data as Map?)?['items'] as List?) ?? const [];
        if (items.isEmpty) return const SizedBox.shrink();
        return Column(children: [
          for (final raw in items)
            Builder(builder: (context) {
              final n = raw as Map;
              return Card(
                margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                color: Colors.amber.shade50,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [
                      const Icon(Icons.mark_email_unread_outlined, color: Colors.brown),
                      const SizedBox(width: 8),
                      Expanded(child: Text('${tr(context, 'Message for your flat')} · ${tr(context, n['category'] as String? ?? '')}', style: const TextStyle(fontWeight: FontWeight.bold))),
                    ]),
                    const SizedBox(height: 6),
                    Text('${n['message']}'),
                    const SizedBox(height: 6),
                    Text('${tr(context, 'Society office')} · ${shortDateTime(n['createdAt'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
              );
            }),
        ]);
      },
    );
  }
}

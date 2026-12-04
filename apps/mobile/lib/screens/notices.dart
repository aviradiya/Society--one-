import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

class NoticesScreen extends StatelessWidget {
  const NoticesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return LoadingList(
      load: () async => ((await Api.instance.get('/society/notices?pageSize=50')) as Map)['items'] as List,
      empty: 'No notices right now.',
      itemBuilder: (context, n, refresh) {
        final priority = n['priority'] as String? ?? 'normal';
        final color = priority == 'emergency' ? Colors.red : priority == 'important' ? Colors.orange : Colors.blueGrey;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: color.shade200)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(n['title'] as String, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              const SizedBox(height: 6),
              Text(n['body'] as String),
              const SizedBox(height: 8),
              Text('${n['createdByName'] ?? 'Society office'} · ${shortDateTime(n['publishedAt'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
            ]),
          ),
        );
      },
    );
  }
}

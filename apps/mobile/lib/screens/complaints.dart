import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

const _categories = ['Maintenance', 'Plumbing', 'Electrical', 'Lift', 'Security', 'Cleaning', 'Parking', 'Other'];

class ComplaintsScreen extends StatefulWidget {
  const ComplaintsScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  final listKey = GlobalKey<LoadingListState>();

  Future<void> create() async {
    final title = TextEditingController();
    final description = TextEditingController();
    String category = 'Maintenance';
    String priority = 'normal';
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('નવી ફરિયાદ', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          TextField(controller: title, maxLength: 180, decoration: const InputDecoration(labelText: 'વિષય')),
          TextField(controller: description, maxLines: 3, decoration: const InputDecoration(labelText: 'વિગત')),
          DropdownButtonFormField<String>(
            initialValue: category, decoration: const InputDecoration(labelText: 'પ્રકાર'),
            items: [for (final c in _categories) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setSheet(() => category = v ?? category),
          ),
          DropdownButtonFormField<String>(
            initialValue: priority, decoration: const InputDecoration(labelText: 'કેટલું તાત્કાલિક'),
            items: const [
              DropdownMenuItem(value: 'low', child: Text('ઓછું')),
              DropdownMenuItem(value: 'normal', child: Text('સામાન્ય')),
              DropdownMenuItem(value: 'high', child: Text('વધુ')),
              DropdownMenuItem(value: 'urgent', child: Text('તાત્કાલિક')),
            ],
            onChanged: (v) => setSheet(() => priority = v ?? priority),
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              final ok = await attempt(ctx, () => Api.instance.post('/society/complaints', {
                'title': title.text.trim(), 'description': description.text.trim(), 'category': category, 'priority': priority,
              }));
              if (ok && ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Padding(padding: EdgeInsets.all(12), child: Text('ફરિયાદ મોકલો')),
          ),
        ]),
      )),
    );
    if (saved == true && mounted) {
      showMessage(context, 'ફરિયાદ નોંધાઈ');
      listKey.currentState?.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/complaints?pageSize=50')) as Map)['items'] as List,
        empty: 'કોઈ ફરિયાદ નથી.',
        itemBuilder: (context, c, refresh) => Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ListTile(
            title: Text(c['title'] as String),
            subtitle: Text('${c['category']} · ${shortDate(c['createdAt'] as String?)} · ${c['commentCount'] ?? 0} જવાબ'),
            trailing: StatusChip(c['status'] as String),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => ComplaintDetail(id: c['complaintId'] as String, membership: widget.membership)));
              refresh();
            },
          ),
        ),
      ),
      Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(onPressed: create, icon: const Icon(Icons.add), label: const Text('નવી ફરિયાદ'))),
    ]);
  }
}

class ComplaintDetail extends StatefulWidget {
  const ComplaintDetail({super.key, required this.id, required this.membership});
  final String id;
  final Membership membership;
  @override
  State<ComplaintDetail> createState() => _ComplaintDetailState();
}

class _ComplaintDetailState extends State<ComplaintDetail> {
  Map<String, dynamic>? data;
  final reply = TextEditingController();

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    await attempt(context, () async {
      final d = await Api.instance.get('/society/complaints/${widget.id}') as Map;
      if (mounted) setState(() => data = Map<String, dynamic>.from(d));
    });
  }

  Future<void> send() async {
    if (reply.text.trim().isEmpty) return;
    final ok = await attempt(context, () => Api.instance.post('/society/complaints/${widget.id}/comments', {'body': reply.text.trim()}));
    if (ok) { reply.clear(); load(); }
  }

  Future<void> setStatus(String status) async {
    await attempt(context, () => Api.instance.patch('/society/complaints/${widget.id}/status', {'status': status}), success: 'બદલાયું');
    load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final status = d?['status'] as String?;
    final mine = d?['createdBy'] == widget.membership.json['userId'];
    return Scaffold(
      appBar: AppBar(title: const Text('ફરિયાદ')),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [Expanded(child: Text(d['title'] as String, style: Theme.of(context).textTheme.titleLarge)), StatusChip(status!)]),
                const SizedBox(height: 8),
                Text(d['description'] as String),
                const SizedBox(height: 8),
                Text('${d['category']} · ${shortDateTime(d['createdAt'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
                if (mine && status == 'resolved')
                  Padding(padding: const EdgeInsets.only(top: 12), child: Row(children: [
                    Expanded(child: FilledButton(onPressed: () => setStatus('closed'), child: const Text('બરાબર છે, બંધ કરો'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => setStatus('reopened'), child: const Text('હજી પ્રશ્ન છે'))),
                  ])),
                if (mine && status == 'closed')
                  TextButton(onPressed: () => setStatus('reopened'), child: const Text('ફરી ખોલો')),
                const Divider(height: 32),
                for (final c in (d['comments'] as List? ?? []))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text((c as Map)['authorName'] as String? ?? '—', style: const TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: Text('${c['body']}\n${shortDateTime(c['createdAt'] as String?)}'),
                  ),
              ])),
              SafeArea(child: Padding(
                padding: const EdgeInsets.all(8),
                child: Row(children: [
                  Expanded(child: TextField(controller: reply, decoration: const InputDecoration(hintText: 'જવાબ લખો…', border: OutlineInputBorder()))),
                  IconButton(onPressed: send, icon: const Icon(Icons.send)),
                ]),
              )),
            ]),
    );
  }
}

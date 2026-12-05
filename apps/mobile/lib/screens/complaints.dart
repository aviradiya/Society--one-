import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import 'office/office_widgets.dart' show WhatsAppShareButton;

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
    bool anonymous = false;
    // Whether this society allows anonymous complaints (Society Admin setting).
    var allowAnonymous = true;
    var limit = 3;
    try {
      final st = await Api.instance.get('/society/complaints/settings') as Map;
      allowAnonymous = st['allowAnonymous'] != false;
      limit = (st['anonymousMonthlyLimit'] as num?)?.toInt() ?? 3;
    } catch (_) {/* older server: keep defaults */}
    if (!mounted) return;
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('New complaint', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          TextField(controller: title, maxLength: 180, decoration: const InputDecoration(labelText: 'Subject')),
          TextField(controller: description, maxLines: 3, decoration: const InputDecoration(labelText: 'Details')),
          DropdownButtonFormField<String>(
            initialValue: category, decoration: const InputDecoration(labelText: 'Category'),
            items: [for (final c in _categories) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setSheet(() => category = v ?? category),
          ),
          DropdownButtonFormField<String>(
            initialValue: priority, decoration: const InputDecoration(labelText: 'Priority'),
            items: const [
              DropdownMenuItem(value: 'low', child: Text('Low')),
              DropdownMenuItem(value: 'normal', child: Text('Normal')),
              DropdownMenuItem(value: 'high', child: Text('High')),
              DropdownMenuItem(value: 'urgent', child: Text('Urgent')),
            ],
            onChanged: (v) => setSheet(() => priority = v ?? priority),
          ),
          const SizedBox(height: 8),
          if (allowAnonymous) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.visibility_off_outlined),
              title: const Text('Hide my name'),
              subtitle: const Text('Nobody in the society — not even the committee — will see your name, number or flat.'),
              value: anonymous,
              onChanged: (v) => setSheet(() => anonymous = v),
            ),
            if (anonymous)
              Text(
                'Please use this honestly. Up to $limit anonymous complaints in 30 days. '
                'Your identity is kept by the app provider and is shared only if the law requires it. '
                'For a problem inside your flat (e.g. a leak), keep your name so they know where to come.',
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
          ],
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              final ok = await attempt(ctx, () => Api.instance.post('/society/complaints', {
                'title': title.text.trim(), 'description': description.text.trim(), 'category': category, 'priority': priority,
                'isAnonymous': anonymous,
              }));
              if (ok && ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Padding(padding: EdgeInsets.all(12), child: Text('Submit complaint')),
          ),
        ])),
      )),
    );
    if (saved == true && mounted) {
      showMessage(context, 'Complaint submitted to the committee');
      listKey.currentState?.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/complaints?pageSize=50')) as Map)['items'] as List,
        empty: 'No complaints.',
        itemBuilder: (context, c, refresh) => Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ListTile(
            leading: c['isAnonymous'] == true ? const Icon(Icons.visibility_off_outlined) : null,
            title: Text(c['title'] as String),
            subtitle: Text([
              c['category'],
              if (widget.membership.isOffice) c['isAnonymous'] == true ? 'Anonymous' : (c['unitNumber'] ?? c['createdByName'] ?? 'Common area'),
              shortDate(c['createdAt'] as String?),
              '${c['commentCount'] ?? 0} replies',
            ].join(' · ')),
            trailing: StatusChip(c['status'] as String),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => ComplaintDetail(id: c['complaintId'] as String, membership: widget.membership)));
              refresh();
            },
          ),
        ),
      ),
      Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(onPressed: create, icon: const Icon(Icons.add), label: const Text('New complaint'))),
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
    await attempt(context, () => Api.instance.patch('/society/complaints/${widget.id}/status', {'status': status}), success: 'Updated');
    load();
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    final status = d?['status'] as String?;
    final mine = d?['mine'] == true || d?['createdBy'] == widget.membership.json['userId'];
    final anonymous = d?['isAnonymous'] == true;
    return Scaffold(
      appBar: AppBar(title: const Text('Complaint')),
      body: d == null
          ? const Center(child: CircularProgressIndicator())
          : Column(children: [
              Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
                Row(children: [Expanded(child: Text(d['title'] as String, style: Theme.of(context).textTheme.titleLarge)), StatusChip(status!)]),
                const SizedBox(height: 8),
                Text(d['description'] as String),
                const SizedBox(height: 8),
                Text('${d['category']} · ${shortDateTime(d['createdAt'] as String?)}', style: Theme.of(context).textTheme.bodySmall),
                if (anonymous)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Row(children: [
                    const Icon(Icons.visibility_off_outlined, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text(mine ? 'Your name is hidden from everyone else.' : 'From: Anonymous member')),
                  ]))
                else if (widget.membership.isOffice && !mine)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(
                      'From: ${d['createdByName'] ?? '—'}${d['unitNumber'] != null ? ' · Flat ${d['unitNumber']}' : ''}')),
                if (mine && status == 'resolved')
                  Padding(padding: const EdgeInsets.only(top: 12), child: Row(children: [
                    Expanded(child: FilledButton(onPressed: () => setStatus('closed'), child: const Text('Resolved, close it'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => setStatus('reopened'), child: const Text('Still a problem'))),
                  ])),
                if (mine && status == 'closed')
                  TextButton(onPressed: () => setStatus('reopened'), child: const Text('Reopen')),
                if (widget.membership.isOffice && (status == 'resolved' || status == 'closed'))
                  Padding(padding: const EdgeInsets.only(top: 8), child: WhatsAppShareButton(
                    compact: true, label: 'Tell the WhatsApp group it is fixed',
                    text: () => '✅ *Fixed:* ${d['title']}\n\nThank you for your patience. — Society office',
                  )),
                if (widget.membership.isOffice && !mine)
                  Padding(padding: const EdgeInsets.only(top: 12), child: Wrap(spacing: 8, runSpacing: 4, children: [
                    for (final s in const {'in_progress': 'Work started', 'resolved': 'Resolved', 'closed': 'Close'}.entries)
                      if (s.key != status) ActionChip(label: Text(s.value), onPressed: () => setStatus(s.key)),
                  ])),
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
                  Expanded(child: TextField(controller: reply, decoration: const InputDecoration(hintText: 'Write a reply…', border: OutlineInputBorder()))),
                  IconButton(onPressed: send, icon: const Icon(Icons.send)),
                ]),
              )),
            ]),
    );
  }
}

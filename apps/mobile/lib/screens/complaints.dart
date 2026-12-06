import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import 'office/office_widgets.dart' show WhatsAppShareButton, confirm, shareToWhatsApp;

const _categories = ['Maintenance', 'Plumbing', 'Electrical', 'Lift', 'Security', 'Cleaning', 'Parking', 'Other'];

/// Same labels as the server's NEIGHBOUR_REASONS.
const neighbourReasons = <String, (String, IconData)>{
  'noise': ('Noise / jumping', Icons.volume_up_outlined),
  'water': ('Water spilling or dripping', Icons.water_drop_outlined),
  'volume': ('Loud TV / music', Icons.tv_outlined),
  'parking': ('Wrong parking', Icons.local_parking),
  'garbage': ('Garbage', Icons.delete_outline),
  'pets': ('Pets', Icons.pets),
  'smoking': ('Smoking', Icons.smoke_free),
  'other': ('Other', Icons.more_horiz),
};

String reviewLabel(String? s) => switch (s) {
      'pending_review' => 'Waiting for president',
      'approved' => 'Accepted',
      'rejected' || 'flagged' => 'Not accepted',
      _ => '',
    };

class ComplaintsScreen extends StatefulWidget {
  const ComplaintsScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<ComplaintsScreen> createState() => _ComplaintsScreenState();
}

class _ComplaintsScreenState extends State<ComplaintsScreen> {
  final listKey = GlobalKey<LoadingListState>();

  Future<void> create() async {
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
        padding: EdgeInsets.fromLTRB(20, 20, 20, sheetBottom(ctx) + 20),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('New complaint', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          // One box, like a WhatsApp message. The office sees its first line as the subject.
          TextField(controller: description, minLines: 3, maxLines: 6, autofocus: true, textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'What is the problem?', hintText: 'e.g. Water flow is slow in A wing since morning')),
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
                'description': description.text.trim(), 'category': category, 'priority': priority,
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

  Future<void> chooseType() async {
    final type = await showModalBottomSheet<String>(context: context, showDragHandle: true, builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(leading: const Icon(Icons.build_outlined), title: const Text('Society problem'), subtitle: const Text('Lift, water supply, cleaning, security…'), onTap: () => Navigator.pop(ctx, 'normal')),
      ListTile(leading: const Icon(Icons.home_outlined), title: const Text('About a neighbour'),
          subtitle: const Text('Noise, water, loud TV, parking… Your name stays hidden'), onTap: () => Navigator.pop(ctx, 'neighbour')),
    ])));
    if (type == 'normal') await create();
    if (type == 'neighbour') await createNeighbour();
  }

  Future<void> createNeighbour() async {
    Map settings = const {};
    List flats = const [];
    try {
      settings = await Api.instance.get('/society/complaints/settings') as Map;
      flats = ((await Api.instance.get('/society/units/directory')) as Map)['items'] as List? ?? const [];
    } catch (e) {
      if (mounted) showMessage(context, e.toString());
      return;
    }
    if (!mounted) return;
    if (settings['allowAnonymous'] == false) {
      showMessage(context, 'Your society has turned off anonymous complaints. Please use "Society problem" with your name.');
      return;
    }
    final myUnit = widget.membership.json['unitId'];
    final options = [for (final f in flats) if ((f as Map)['unitId'] != myUnit) Map<String, dynamic>.from(f)];
    String reason = 'noise';
    String? unitId;
    var confirmed = false;
    final details = TextEditingController();
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, sheetBottom(ctx) + 20),
        child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('Complaint about a neighbour', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 4),
          const Row(children: [
            Icon(Icons.visibility_off_outlined, size: 16, color: Colors.black54), SizedBox(width: 6),
            Expanded(child: Text('Your name and flat stay hidden. The president checks it first.', style: TextStyle(color: Colors.black54))),
          ]),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 6, children: [
            for (final e in neighbourReasons.entries)
              ChoiceChip(avatar: Icon(e.value.$2, size: 18), label: Text(e.value.$1), selected: reason == e.key, onSelected: (_) => setSheet(() => reason = e.key)),
          ]),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: unitId,
            decoration: const InputDecoration(labelText: 'Which flat?'),
            items: [for (final f in options) DropdownMenuItem(value: f['unitId'] as String, child: Text(f['unitNumber'] as String))],
            onChanged: (v) => setSheet(() => unitId = v),
          ),
          const SizedBox(height: 12),
          TextField(controller: details, maxLines: 3, decoration: const InputDecoration(labelText: 'What happens? (optional)', hintText: 'e.g. Every night after 11 pm')),
          if (reason == 'water')
            const Padding(padding: EdgeInsets.only(top: 8), child: Text(
              'Tip: if water is leaking INTO your flat, file it as a "Society problem" with your name — someone may need to visit.',
              style: TextStyle(fontSize: 12, color: Colors.black54))),
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: confirmed,
            onChanged: (v) => setSheet(() => confirmed = v ?? false),
            title: const Text('I confirm this complaint is true', style: TextStyle(fontSize: 14)),
          ),
          const Text('Up to 3 anonymous complaints in 30 days, and one per flat per week. False complaints can pause this option.',
              style: TextStyle(fontSize: 12, color: Colors.black54)),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: unitId == null || !confirmed ? null : () async {
              final label = neighbourReasons[reason]!.$1;
              final flat = options.firstWhere((f) => f['unitId'] == unitId)['unitNumber'];
              final text = details.text.trim();
              final ok = await attempt(ctx, () => Api.instance.post('/society/complaints', {
                'title': '$label — Flat $flat', 'description': text.isEmpty ? label : text, 'category': label,
                'priority': 'normal', 'aboutUnitId': unitId,
              }));
              if (ok && ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Padding(padding: EdgeInsets.all(12), child: Text('Send to president')),
          ),
        ])),
      )),
    );
    if (saved == true && mounted) {
      showMessage(context, 'Sent. The president will check it — your name stays hidden.');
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
            // Bold title, then a lighter meta line, so the two don't read as one sentence.
            title: Padding(
              padding: const EdgeInsets.only(bottom: 2),
              child: Text(c['title'] as String, maxLines: 2, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            ),
            // Status sits under the text, never beside it: on phones with big fonts a label on the
            // right squeezed the text into one letter per line.
            subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text([
                c['category'],
                if (c['targetUnitNumber'] != null) 'About flat ${c['targetUnitNumber']}',
                if (widget.membership.isOffice && c['targetUnitNumber'] == null) c['isAnonymous'] == true ? 'Anonymous' : (c['unitNumber'] ?? c['createdByName'] ?? 'Common area'),
                shortDate(c['createdAt'] as String?),
                '${c['commentCount'] ?? 0} replies',
              ].join(' · '), style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
              const SizedBox(height: 6),
              Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (c['reviewStatus'] == 'pending_review')
                  const Icon(Icons.hourglass_top, color: Colors.orange, size: 18)
                else if (c['reviewStatus'] == 'rejected' || c['reviewStatus'] == 'flagged')
                  const Icon(Icons.block, color: Colors.grey, size: 18)
                else
                  StatusChip(c['status'] as String),
                if (c['reviewStatus'] != null && c['reviewStatus'] != 'approved') Text(reviewLabel(c['reviewStatus'] as String?)),
              ]),
            ]),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => ComplaintDetail(id: c['complaintId'] as String, membership: widget.membership)));
              refresh();
            },
          ),
        ),
      ),
      Positioned(right: 16, bottom: 16 + MediaQuery.paddingOf(context).bottom, child: FloatingActionButton.extended(heroTag: 'complaint-fab', onPressed: chooseType, icon: const Icon(Icons.add), label: const Text('New complaint'))),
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

  Future<void> review(String decision) async {
    String? note;
    if (decision != 'approve') {
      note = await askText(context, decision == 'flag' ? 'Why is it false or abusive?' : 'Why not accepted?',
          hint: 'The complainant will see this (optional)');
      if (note == null) return;
    }
    if (!mounted) return;
    await attempt(context, () => Api.instance.patch('/society/complaints/${widget.id}/review', {'decision': decision, 'note': note}),
        success: decision == 'approve' ? 'Accepted. The flat has been informed politely.' : 'Done.');
    load();
  }

  /// Only named, common complaints go to the group: never anonymous ones or ones about a flat.
  bool get shareable => data != null && data!['isAnonymous'] != true && data!['targetUnitNumber'] == null;

  /// What the office posts in the society WhatsApp group for this complaint's status.
  String groupMessage(String status) {
    final title = data?['title'] ?? '';
    return switch (status) {
      'in_progress' => '🔧 *Work started:* $title\n\nWe will tell you once it is fixed. — Society office',
      'resolved' || 'closed' => '✅ *Fixed:* $title\n\nThank you for your patience. — Society office',
      _ => '📝 *Complaint noted:* $title\n\nThe office is looking into it. — Society office',
    };
  }

  Future<void> setStatus(String status) async {
    final ok = await attempt(context, () => Api.instance.patch('/society/complaints/${widget.id}/status', {'status': status}), success: 'Updated');
    // Office: offer to tell the group right away when work starts or the problem is fixed.
    if (ok && mounted && widget.membership.isOffice && shareable && (status == 'in_progress' || status == 'resolved')) {
      final message = groupMessage(status);
      if (await confirm(context, 'Tell the society WhatsApp group?', body: message, yes: 'Open WhatsApp') && mounted) {
        await shareToWhatsApp(context, message);
      }
    }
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
                if (d['targetUnitNumber'] != null)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text('About flat ${d['targetUnitNumber']}',
                      style: const TextStyle(fontWeight: FontWeight.w600))),
                if (mine && d['reviewStatus'] != null)
                  Card(
                    margin: const EdgeInsets.only(top: 12),
                    color: d['reviewStatus'] == 'pending_review' ? Colors.orange.shade50 : d['reviewStatus'] == 'approved' ? Colors.green.shade50 : Colors.grey.shade100,
                    child: Padding(padding: const EdgeInsets.all(12), child: Text(switch (d['reviewStatus']) {
                      'pending_review' => '⏳ Waiting for the president to check it. Your name is hidden.',
                      'approved' => d['targetUnitNumber'] != null ? '✅ Accepted. The flat has been asked politely by the society office.' : '✅ Accepted by the society office.',
                      _ => '❌ Not accepted${d['reviewNote'] != null ? ': ${d['reviewNote']}' : ''}',
                    })),
                  ),
                if (!mine && d['reviewStatus'] == 'pending_review' && widget.membership.role == 'society_admin')
                  Card(
                    margin: const EdgeInsets.only(top: 12),
                    color: Colors.orange.shade50,
                    child: Padding(padding: const EdgeInsets.all(12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Text('Anonymous complaint — your decision', style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      if (d['aboutFlat'] is Map) ...[
                        Text('Flat ${d['targetUnitNumber']}: ${(((d['aboutFlat'] as Map)['residents'] as List?) ?? const []).join(', ').isEmpty ? 'no members yet' : ((d['aboutFlat'] as Map)['residents'] as List).join(', ')}'),
                        Text('${(d['aboutFlat'] as Map)['peopleComplained30d']} different people complained about this flat in 30 days.'),
                        const SizedBox(height: 6),
                      ],
                      const Text('Who complained is hidden from you too.', style: TextStyle(fontSize: 12, color: Colors.black54)),
                      const SizedBox(height: 8),
                      FilledButton.icon(onPressed: () => review('approve'), icon: const Icon(Icons.check),
                          label: Text(d['targetUnitNumber'] != null ? 'Accept and inform the flat' : 'Accept')),
                      const SizedBox(height: 6),
                      Row(children: [
                        Expanded(child: OutlinedButton(onPressed: () => review('reject'), child: const Text('Not accepted'))),
                        const SizedBox(width: 8),
                        Expanded(child: OutlinedButton(onPressed: () => review('flag'), child: const Text('False / abusive'))),
                      ]),
                    ])),
                  ),
                if (mine && status == 'resolved')
                  Padding(padding: const EdgeInsets.only(top: 12), child: Row(children: [
                    Expanded(child: FilledButton(onPressed: () => setStatus('closed'), child: const Text('Resolved, close it'))),
                    const SizedBox(width: 8),
                    Expanded(child: OutlinedButton(onPressed: () => setStatus('reopened'), child: const Text('Still a problem'))),
                  ])),
                if (mine && status == 'closed')
                  TextButton(onPressed: () => setStatus('reopened'), child: const Text('Reopen')),
                if (widget.membership.isOffice && shareable)
                  Padding(padding: const EdgeInsets.only(top: 8), child: WhatsAppShareButton(
                    compact: true, label: 'Tell the WhatsApp group',
                    text: () => groupMessage(status ?? 'open'),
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

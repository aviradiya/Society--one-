import 'package:flutter/material.dart';
import '../../localization.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../api.dart';
import '../../widgets.dart';
import 'office_widgets.dart';

const roleLabels = <String, String>{
  'resident': 'Resident', 'committee_member': 'Committee', 'guard': 'Security Guard', 'society_admin': 'Society Admin',
};

/// Society Admin: members, flats and invitations — everything to bring people into the app.
class MembersScreen extends StatefulWidget {
  const MembersScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<MembersScreen> createState() => _MembersScreenState();
}

class _MembersScreenState extends State<MembersScreen> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 3, vsync: this);
  List<dynamic>? members;
  List<dynamic>? units;
  List<dynamic>? invitations;
  String? error;
  String search = '';

  @override
  void initState() {
    super.initState();
    tabs.addListener(() { if (!tabs.indexIsChanging) setState(() {}); });
    loadAll();
  }

  @override
  void dispose() {
    tabs.dispose();
    super.dispose();
  }

  Future<void> loadAll() async {
    try {
      final allMembers = <dynamic>[];
      for (var page = 1; page <= 50; page++) {
        final m = jsonMap(await Api.instance.get('/society/invitations/members?page=$page&pageSize=100&search=${Uri.encodeQueryComponent(search)}'));
        final items = jsonItems(m);
        allMembers.addAll(items);
        if (items.length < 100) break;
      }
      final allUnits = <dynamic>[];
      for (var page = 1; page <= 50; page++) {
        final u = jsonMap(await Api.instance.get('/society/units?page=$page&pageSize=100'));
        final items = jsonItems(u);
        allUnits.addAll(items);
        if (items.length < 100) break;
      }
      final i = jsonMap(await Api.instance.get('/society/invitations?page=1&pageSize=50'));
      if (!mounted) return;
      setState(() {
        members = allMembers;
        units = allUnits;
        invitations = jsonItems(i);
        error = null;
      });
    } catch (e) {
      if (mounted) setState(() => error = friendlyError(e));
    }
  }

  List<Map<String, dynamic>> get activeUnits => [
        for (final u in units ?? const []) if ((u as Map)['status'] == 'active') Map<String, dynamic>.from(u),
      ];

  // ── Invitations ──

  Future<void> invite() async {
    final phone = TextEditingController(text: '+91');
    final guardName = TextEditingController();
    try {
    var role = 'resident';
    String? unitId;
    final go = await showFormSheet<bool>(context, title: tr(context, 'Add a member'), builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (role == 'guard') ...[
          // Own key: without it Flutter reused the phone field's state, so the name opened a number keypad.
          TextField(
            key: const ValueKey('guard-name-field'),
            controller: guardName,
            keyboardType: TextInputType.name,
            textInputAction: TextInputAction.next,
            textCapitalization: TextCapitalization.words,
            decoration: box('Guard Name *'),
          ),
          fieldGap,
        ],
        TextField(key: const ValueKey('member-phone-field'), controller: phone, keyboardType: TextInputType.phone, decoration: box(tr(context, 'Mobile number'), hint: '+919876543210')),
        fieldGap,
        Wrap(spacing: 8, children: [
          for (final r in ['resident', 'guard'])
            ChoiceChip(label: Text(tr(context, roleLabels[r]!)), selected: role == r, onSelected: (_) => setSheet(() => role = r)),
        ]),
        if (role == 'resident') ...[
          fieldGap,
          DropdownButtonFormField<String?>(isExpanded: true, 
            initialValue: unitId,
            decoration: box(tr(context, 'Flat')),
            items: [
              DropdownMenuItem<String?>(value: null, child: Text(tr(context, 'No flat'))),
              for (final u in activeUnits) DropdownMenuItem<String?>(value: '${u['unitId']}', child: Text('${u['unitNumber'] ?? ''}')),
            ],
            onChanged: (v) => setSheet(() => unitId = v),
          ),
          if (activeUnits.isEmpty)
            Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr(context, 'Tip: add flats first in the Flats tab.'))),
        ] else
          Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr(context, 'Security Guards do not need a flat number.'))),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(context, 'Create invitation'))),
      ],
    ));
    if (go != true || !mounted) return;
    if (role == 'guard' && guardName.text.trim().isEmpty) {
      showMessage(context, 'Enter the guard name');
      return;
    }
    final e164 = toE164(phone.text);
    if (e164 == null) {
      showMessage(context, tr(context, 'Enter a valid mobile number, e.g. 9876543210'));
      return;
    }
    if (role == 'resident' && unitId == null) {
      final ok = await confirm(context, tr(context, 'No flat selected'), body: tr(context, 'This resident will not see any bills until you give them a flat. Continue?'), yes: tr(context, 'Continue'));
      if (!ok || !mounted) return;
    }
    Map? result;
    final ok = await attempt(context, () async {
      result = jsonMapOrNull(await Api.instance.post('/society/invitations', {'phoneE164': e164, 'roleCode': role, 'unitId': unitId, if (role == 'guard') 'displayName': guardName.text.trim()}));
    });
    if (!ok || !mounted) return;
    final secret = jsonText(result?['secret']) ?? '';
    loadAll();
    await showInvitationCode(e164, roleLabels[role]!, secret, jsonText(result?['expiresAt']));
    } finally {
      disposeLater([phone, guardName]);
    }
  }

  Future<void> showInvitationCode(String phone, String role, String secret, String? expiresAt) async {
    final text = 'Namaste 🙏 You are invited to our society on the DigiNest app as $role.\n\n'
        '1. Install the DigiNest app\n'
        '2. Log in with this mobile number: $phone\n'
        '3. Paste this invitation code and tap Join:\n\n$secret\n\n'
        'The code works once and expires on ${shortDate(expiresAt)}.';
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      title: Text(tr(context, 'Invitation ready')),
      content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('${tr(context, 'Send this code to this number. Shown only now.')} ($phone)'),
        const SizedBox(height: 12),
        SelectableText(secret, style: const TextStyle(fontFamily: 'monospace', fontWeight: FontWeight.bold)),
      ])),
      actions: [
        TextButton(onPressed: () async {
          await Clipboard.setData(ClipboardData(text: secret));
          if (ctx.mounted) showMessage(ctx, tr(context, 'Code copied'));
        }, child: Text(tr(context, 'Copy code'))),
        FilledButton.icon(
          icon: const Icon(Icons.share),
          label: const Text('WhatsApp'),
          onPressed: () async {
            final digits = phone.replaceAll('+', '');
            final uri = Uri.parse('https://wa.me/$digits?text=${Uri.encodeComponent(text)}');
            final opened = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
            if (!opened) {
              await Clipboard.setData(ClipboardData(text: text));
              if (ctx.mounted) showMessage(ctx, tr(context, 'WhatsApp not found. Message copied — paste it in any chat.'));
            }
          },
        ),
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(context, 'Done'))),
      ],
    ));
  }

  Future<void> revoke(Map<String, dynamic> inv) async {
    if (!await confirm(context, '${tr(context, 'Cancel invitation for')} ${inv['phone']}?')) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.delete('/society/invitations/${inv['invitationId']}'), success: tr(context, 'Invitation cancelled.'));
    loadAll();
  }

  // ── Flats ──

  Future<void> addFlat() async {
    final number = TextEditingController();
    final floor = TextEditingController();
    final area = TextEditingController();
    try {
    final go = await showFormSheet<bool>(context, title: tr(context, 'Add a flat'), builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: number, textCapitalization: TextCapitalization.characters, decoration: box(tr(context, 'Flat number'), hint: unitHasFloors(context) ? 'e.g. A-101' : 'e.g. 35')),
        fieldGap,
        // Bungalows, houses and row-houses have no floors: the Floor / માળ field is hidden.
        if (unitHasFloors(context)) ...[
          TextField(controller: floor, keyboardType: TextInputType.number, decoration: box(tr(context, 'Floor (optional)'))),
          fieldGap,
        ],
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(context, 'Add flat'))),
      ],
    ));
    if (go != true || !mounted) return;
    if (number.text.trim().isEmpty) {
      showMessage(context, tr(context, 'Enter the flat number'));
      return;
    }
    await attempt(context, () => Api.instance.post('/society/units', {
      'unitNumber': number.text.trim(),
      'floorNumber': unitHasFloors(context) ? int.tryParse(floor.text.trim()) : null,
      'areaSqft': num.tryParse(area.text.trim()),
    }), success: '${tr(context, 'Flat')} ${number.text.trim()} ${tr(context, 'added.')}');
    loadAll();
    } finally {
      disposeLater([number, floor, area]);
    }
  }

  /// Many flats at once: by wing + floors, or by pasting a list.
  Future<void> addManyFlats() async {
    final wing = TextEditingController(text: 'A');
    final fromFloor = TextEditingController(text: '1');
    final toFloor = TextEditingController(text: '4');
    final perFloor = TextEditingController(text: '4');
    final area = TextEditingController();
    final pasted = TextEditingController();
    try {
    // "By floors" only makes sense for flats; bungalows / houses / row-houses paste a list.
    final floorsAllowed = unitHasFloors(context);
    var byFloors = floorsAllowed;
    List<String> preview() {
      if (!byFloors) return parseFlatList(pasted.text);
      final from = int.tryParse(fromFloor.text) ?? 1;
      var to = int.tryParse(toFloor.text) ?? 0;
      if (to > from + 200) to = from + 200;
      var per = int.tryParse(perFloor.text) ?? 0;
      if (per > 50) per = 50;
      if (from < 0 || per < 1) return const [];
      return generateFlatNumbers(wing: wing.text, fromFloor: from, toFloor: to, perFloor: per);
    }
    final go = await showFormSheet<bool>(context, title: tr(context, 'Add many flats'), builder: (ctx, setSheet) {
      final flats = preview();
      final shown = flats.length > 12 ? '${flats.take(6).join(', ')} … ${flats.skip(flats.length - 3).join(', ')}' : flats.join(', ');
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (floorsAllowed) ...[
          SegmentedButton<bool>(
            segments: [
              ButtonSegment(value: true, icon: const Icon(Icons.apartment), label: Text(tr(context, 'By floors'))),
              ButtonSegment(value: false, icon: const Icon(Icons.list_alt), label: Text(tr(context, 'Paste list'))),
            ],
            selected: {byFloors},
            onSelectionChanged: (v) => setSheet(() => byFloors = v.first),
          ),
          fieldGap,
        ],
        if (byFloors) ...[
          TextField(controller: wing, textCapitalization: TextCapitalization.characters, onChanged: (_) => setSheet(() {}),
              decoration: box(tr(context, 'Wing / Tower (optional)'), hint: 'A')),
          fieldGap,
          Row(children: [
            Expanded(child: TextField(controller: fromFloor, keyboardType: TextInputType.number, onChanged: (_) => setSheet(() {}), decoration: box(tr(context, 'From floor'), hint: '0 = ground'))),
            const SizedBox(width: 8),
            Expanded(child: TextField(controller: toFloor, keyboardType: TextInputType.number, onChanged: (_) => setSheet(() {}), decoration: box(tr(context, 'To floor')))),
          ]),
          fieldGap,
          TextField(controller: perFloor, keyboardType: TextInputType.number, onChanged: (_) => setSheet(() {}), decoration: box(tr(context, 'Flats on each floor'))),
        ] else
          TextField(controller: pasted, minLines: 4, maxLines: 8, onChanged: (_) => setSheet(() {}),
              decoration: box(tr(context, 'Flat numbers'), hint: floorsAllowed ? 'One per line or separated by commas\nA-101, A-102, Shop 1' : 'One per line or separated by commas\n1, 2, 3, 35')),
        fieldGap,
        Card(
          color: Theme.of(ctx).colorScheme.primaryContainer,
          margin: EdgeInsets.zero,
          child: Padding(padding: const EdgeInsets.all(12), child: Text(flats.isEmpty ? tr(context, 'No flats yet') : '${flats.length} ${tr(context, 'flats:')} $shown')),
        ),
        fieldGap,
        FilledButton(onPressed: flats.isEmpty || flats.length > 500 ? null : () => Navigator.pop(ctx, true),
            child: Text(flats.length > 500 ? tr(context, 'Max 500 at a time') : '${tr(context, 'Add')} ${flats.length} ${tr(context, 'Flats')}')),
      ]);
    });
    if (go != true || !mounted) return;
    final flats = preview();
    final areaValue = num.tryParse(area.text.trim());
    Map? result;
    final ok = await attempt(context, () async {
      result = jsonMapOrNull(await Api.instance.post('/society/units/bulk', {
        'units': [for (final f in flats) {'unitNumber': f, 'floorNumber': byFloors ? floorOf(f) : null, 'areaSqft': areaValue}],
      }));
    });
    if (!ok || !mounted) return;
    final skipped = (result?['skippedExisting'] as List?) ?? const [];
    showMessage(context, '${result?['created'] ?? 0} ${tr(context, 'flats added')}${skipped.isEmpty ? '' : ' · ${skipped.length} ${tr(context, 'already existed')}'}');
    loadAll();
    } finally {
      disposeLater([wing, fromFloor, toFloor, perFloor, area, pasted]);
    }
  }

  Future<void> chooseFlatAdd() async {
    final many = await showModalBottomSheet<bool>(context: context, showDragHandle: true, builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
      ListTile(leading: const Icon(Icons.add_home_outlined), title: Text(tr(context, 'One flat')), onTap: () => Navigator.pop(ctx, false)),
      ListTile(leading: const Icon(Icons.apartment), title: Text(tr(context, 'Many flats at once')), subtitle: Text(tr(context, unitHasFloors(context) ? 'Whole wing by floors, or paste a list' : 'Paste a list of numbers')), onTap: () => Navigator.pop(ctx, true)),
    ])));
    if (many == null || !mounted) return;
    if (many) {
      await addManyFlats();
    } else {
      await addFlat();
    }
  }

  /// New number for a flat / bungalow ("A-101" → "1"). Members, bills and visitors stay with it.
  Future<void> renameFlat(Map<String, dynamic> u) async {
    final current = '${u['unitNumber'] ?? ''}';
    final value = await askText(context, '${tr(context, 'Change flat number')} — $current',
        initial: current, hint: unitHasFloors(context) ? 'e.g. A-101' : 'e.g. 35', capitalization: TextCapitalization.characters);
    if (value == null || !mounted) return;
    if (value.isEmpty) { showMessage(context, tr(context, 'Enter the flat number')); return; }
    if (value == current) return;
    final ok = await attempt(context, () => Api.instance.patch('/society/units/${u['unitId']}', {'unitNumber': value}),
        success: '${tr(context, 'Number changed:')} $current → $value');
    if (ok) loadAll();
  }

  Future<void> toggleFlat(Map<String, dynamic> u) async {
    final active = u['status'] == 'active';
    if (active && !await confirm(context, '${tr(context, 'Turn off flat')} ${u['unitNumber']}?', body: tr(context, 'It will not get new bills.'))) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.patch('/society/units/${u['unitId']}/status', {'status': active ? 'inactive' : 'active'}));
    loadAll();
  }

  // ── Members ──

  Future<void> changeFlat(Map<String, dynamic> m) async {
    final picked = await showDialog<String>(context: context, builder: (ctx) => SimpleDialog(
      title: Text('${tr(context, 'Flat for')} ${m['name'] ?? m['phone']}'),
      children: [
        SimpleDialogOption(onPressed: () => Navigator.pop(ctx, ''), child: Text(tr(context, 'No flat'))),
        for (final u in activeUnits)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, '${u['unitId']}'), child: Text('${u['unitNumber'] ?? ''}')),
      ],
    ));
    if (picked == null || !mounted) return;
    await attempt(context, () => Api.instance.patch('/society/units/members/${m['membershipId']}/flat', {'unitId': picked.isEmpty ? null : picked}),
        success: tr(context, 'Flat updated.'));
    loadAll();
  }

  Future<void> transferAdmin(Map<String, dynamic> m) async {
    final who = jsonText(m['name'])?.isNotEmpty == true ? '${m['name']}' : '${m['phone'] ?? ''}';
    final ok = await confirm(context, 'Make $who the Society Admin?',
      body: enUnit(context, 'Admin rights will move to this member. Your account will remain a resident with its flat access.'),
      yes: 'Transfer Admin');
    if (!ok || !mounted) return;
    await attempt(context, () => Api.instance.post('/societies/transfer-admin', {'membershipId': m['membershipId']}), success: 'Society Admin role transferred.');
    loadAll();
  }

  /// Tenant moved out, guard quit: they lose access at once. Can be undone.
  Future<void> setMemberActive(Map<String, dynamic> m, bool active) async {
    final who = jsonText(m['name'])?.isNotEmpty == true ? '${m['name']}' : '${m['phone'] ?? ''}';
    if (!active) {
      final ok = await confirm(context, '${tr(context, 'Remove')} $who?',
          body: tr(context, 'They will not be able to open the society in the app any more. You can bring them back later.'), yes: tr(context, 'Remove'));
      if (!ok || !mounted) return;
    }
    await attempt(context, () => Api.instance.patch('/society/units/members/${m['membershipId']}/status', {'status': active ? 'active' : 'inactive'}),
        success: active ? '$who ${tr(context, 'can use the app again.')}' : '$who ${tr(context, 'removed.')}');
    loadAll();
  }

  Widget body() {
    if (error != null) return ListView(children: [Padding(padding: const EdgeInsets.all(24), child: Text(error!, textAlign: TextAlign.center))]);
    if (members == null) return const Center(child: CircularProgressIndicator());
    switch (tabs.index) {
      case 1:
        final flats = [for (final raw in units ?? const []) Map<String, dynamic>.from(raw as Map)];
        // Turned-off flats go to a closed section at the bottom, so the list shows the ones in use.
        final activeFlats = [for (final u in flats) if (u['status'] == 'active') u];
        final offFlats = [for (final u in flats) if (u['status'] != 'active') u];
        Widget unitTile(Map<String, dynamic> u) {
          final active = u['status'] == 'active';
          return ListTile(
            leading: CircleAvatar(child: Text('${u['activeMembers'] ?? 0}')),
            title: Text('${u['unitNumber']}', style: TextStyle(decoration: active ? null : TextDecoration.lineThrough)),
            subtitle: Text([
              if (u['floorNumber'] != null && unitHasFloors(context)) '${tr(context, 'Floor')} ${u['floorNumber']}',
              '${u['activeMembers'] ?? 0} ${tr(context, 'members')}',
            ].join(' · ')),
            onTap: () => renameFlat(u),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(icon: const Icon(Icons.edit_outlined), tooltip: tr(context, 'Change flat number'), onPressed: () => renameFlat(u)),
              Switch(value: active, onChanged: (_) => toggleFlat(u)),
            ]),
          );
        }
        return ListView(padding: const EdgeInsets.only(bottom: 88), children: [
          if (flats.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Text(tr(context, 'No flats yet. Tap “Add flats” — you can add a whole wing at once.'), textAlign: TextAlign.center)),
          for (final u in activeFlats) unitTile(u),
          if (offFlats.isNotEmpty)
            ExpansionTile(
              key: const ValueKey('turned-off-flats'),
              leading: const Icon(Icons.visibility_off_outlined),
              title: Text('${tr(context, 'Turned off')} (${offFlats.length})'),
              subtitle: Text(tr(context, 'No new bills. Old bills and history stay.')),
              children: [for (final u in offFlats) unitTile(u)],
            ),
        ]);
      case 2:
        final invites = invitations ?? const [];
        return ListView(padding: const EdgeInsets.only(bottom: 88), children: [
          if (invites.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Text(tr(context, 'No invitations yet. Tap + to add a member.'), textAlign: TextAlign.center)),
          for (final raw in invites)
            Builder(builder: (context) {
              final i = Map<String, dynamic>.from(raw as Map);
              final pending = i['status'] == 'pending';
              return ListTile(
                title: Text('${i['phone']}'),
                subtitle: Text('${tr(context, roleLabels[i['role']] ?? i['role'])}${i['unit'] != null ? ' · ${tr(context, 'Flat')} ${i['unit']}' : ''} · '
                    '${pending ? '${tr(context, 'valid till')} ${shortDate(jsonText(i['expiresAt']))}' : i['status']}'),
                trailing: pending ? TextButton(onPressed: () => revoke(i), child: Text(tr(context, 'Cancel'))) : null,
              );
            }),
        ]);
      default:
        final people = members ?? const [];
        return ListView(padding: const EdgeInsets.only(bottom: 88), children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: tr(context, 'Search name, phone or flat'), border: const OutlineInputBorder(), isDense: true),
              textInputAction: TextInputAction.search,
              onSubmitted: (v) { search = v.trim(); loadAll(); },
            ),
          ),
          if (people.isEmpty) Padding(padding: const EdgeInsets.all(32), child: Text(tr(context, 'No members found.'), textAlign: TextAlign.center)),
          for (final raw in people)
            Builder(builder: (context) {
              final m = Map<String, dynamic>.from(raw as Map);
              final active = m['status'] == 'active';
              final hasName = jsonText(m['name'])?.isNotEmpty == true;
              return ListTile(
                title: Text(hasName ? '${m['name']}' : '${m['phone'] ?? ''}',
                    style: TextStyle(decoration: active ? null : TextDecoration.lineThrough)),
                subtitle: Text('${tr(context, roleLabels[m['role']] ?? m['role'])} · ${m['unit'] != null ? '${tr(context, 'Flat')} ${m['unit']}' : tr(context, 'No flat')}${hasName ? ' · ${m['phone']}' : ''}${active ? '' : ' · ${tr(context, 'Removed')}'}'),
                trailing: PopupMenuButton<String>(
                  onSelected: (choice) {
                    if (choice == 'flat') changeFlat(m);
                    if (choice == 'remove') setMemberActive(m, false);
                    if (choice == 'restore') setMemberActive(m, true);
                    if (choice == 'admin') transferAdmin(m);
                  },
                  itemBuilder: (_) => [
                    // Admins can set a flat too (e.g. the president's own flat, so they get their bills and visitors).
                    if (active) PopupMenuItem(value: 'flat', child: Text(tr(context, 'Change flat'))),
                    if (active && ['resident','committee_member'].contains(m['role'])) const PopupMenuItem(value: 'admin', child: Text('Make Society Admin')),
                    if (active) PopupMenuItem(value: 'remove', child: Text(tr(context, 'Remove from society'), style: const TextStyle(color: Colors.red))),
                    if (!active) PopupMenuItem(value: 'restore', child: Text(tr(context, 'Bring back'))),
                  ],
                ),
              );
            }),
        ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(48),
        child: Material(
          color: Theme.of(context).colorScheme.surface,
          // Scrollable so a long unit word ("Bungalows", "Row-Houses", a custom label) is never cut off.
          child: TabBar(controller: tabs, isScrollable: true, tabAlignment: TabAlignment.center,
              tabs: [Tab(text: tr(context, 'Members')), Tab(text: tr(context, 'Flats')), Tab(text: tr(context, 'Invitations'))]),
        ),
      ),
      body: RefreshIndicator(onRefresh: loadAll, child: body()),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'members-fab',
        onPressed: tabs.index == 1 ? chooseFlatAdd : invite,
        icon: Icon(tabs.index == 1 ? Icons.add_home_outlined : Icons.person_add_alt_1),
        label: Text(tabs.index == 1 ? tr(context, 'Add flats') : tr(context, 'Add member')),
      ),
    );
  }
}

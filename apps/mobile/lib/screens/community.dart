import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import 'office/office_widgets.dart' show showFormSheet, confirm, box, fieldGap, isoDay;

const _vehicleTypes = <String, String>{'car': 'Car', 'bike': 'Bike', 'other': 'Other'};
const _vehicleIcons = <String, IconData>{'car': Icons.directions_car, 'bike': Icons.two_wheeler, 'other': Icons.local_shipping_outlined};
const _slots = <String, String>{'morning': 'Morning', 'afternoon': 'Afternoon', 'evening': 'Evening', 'full_day': 'Full day'};

/// Vehicles and parking. Residents see their own flat's; the office sees all and can search.
class VehiclesScreen extends StatefulWidget {
  const VehiclesScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<VehiclesScreen> createState() => _VehiclesScreenState();
}

class _VehiclesScreenState extends State<VehiclesScreen> {
  final listKey = GlobalKey<LoadingListState>();
  List<Map<String, dynamic>> units = [];
  String search = '';

  bool get isOffice => widget.membership.isOffice;

  @override
  void initState() {
    super.initState();
    if (isOffice) _loadUnits();
  }

  Future<void> _loadUnits() async {
    try {
      final data = await Api.instance.get('/society/units/directory') as Map;
      if (mounted) setState(() => units = [for (final u in data['items'] as List) Map<String, dynamic>.from(u as Map)]);
    } catch (_) {}
  }

  Future<void> add() async {
    final number = TextEditingController();
    final slot = TextEditingController();
    String type = 'car';
    String? unitId;
    final go = await showFormSheet<bool>(context, title: 'Add a vehicle', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(spacing: 8, children: [
          for (final e in _vehicleTypes.entries)
            ChoiceChip(label: Text(e.value), selected: type == e.key, onSelected: (_) => setSheet(() => type = e.key)),
        ]),
        fieldGap,
        TextField(controller: number, textCapitalization: TextCapitalization.characters, decoration: box('Vehicle number', hint: 'e.g. GJ01AB1234')),
        fieldGap,
        TextField(controller: slot, decoration: box('Parking slot (optional)', hint: 'e.g. P-12')),
        if (isOffice) ...[
          fieldGap,
          DropdownButtonFormField<String?>(
            initialValue: unitId, isExpanded: true, decoration: box('Flat'),
            items: [for (final u in units) DropdownMenuItem(value: u['unitId'] as String, child: Text(u['unitNumber'] as String))],
            onChanged: (v) => setSheet(() => unitId = v),
          ),
        ],
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ));
    if (go != true || !mounted) return;
    if (number.text.trim().isEmpty) { showMessage(context, 'Enter the vehicle number'); return; }
    if (isOffice && unitId == null) { showMessage(context, 'Choose the flat'); return; }
    await attempt(context, () => Api.instance.post('/society/vehicles', {
      'vehicleType': type, 'number': number.text.trim(),
      'parkingSlot': slot.text.trim().isEmpty ? null : slot.text.trim(),
      if (isOffice) 'unitId': unitId,
    }), success: 'Vehicle added.');
    listKey.currentState?.refresh();
  }

  Future<void> remove(Map<String, dynamic> v) async {
    if (!await confirm(context, 'Remove ${v['number']}?', yes: 'Remove')) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.delete('/society/vehicles/${v['vehicleId']}'), success: 'Removed.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Vehicles & parking')),
      body: Column(children: [
        if (isOffice)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: TextField(
              decoration: box('Search number or flat', hint: null),
              textInputAction: TextInputAction.search,
              onSubmitted: (v) { search = v.trim(); listKey.currentState?.refresh(); },
            ),
          ),
        Expanded(child: LoadingList(
          key: listKey,
          load: () async => ((await Api.instance.get('/society/vehicles${search.isEmpty ? '' : '?search=${Uri.encodeQueryComponent(search)}'}')) as Map)['items'] as List,
          empty: isOffice ? 'No vehicles yet.' : 'No vehicles added. Tap + to add yours.',
          itemBuilder: (context, v, refresh) => Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: ListTile(
              leading: CircleAvatar(child: Icon(_vehicleIcons[v['vehicleType']] ?? Icons.directions_car)),
              title: Text(v['number'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              subtitle: Text([
                _vehicleTypes[v['vehicleType']] ?? v['vehicleType'],
                if (isOffice) 'Flat ${v['unitNumber']}',
                if (v['parkingSlot'] != null) 'Parking ${v['parkingSlot']}',
              ].whereType<String>().join(' · '), style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
              trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => remove(v)),
            ),
          ),
        )),
      ]),
      floatingActionButton: FloatingActionButton.extended(onPressed: add, icon: const Icon(Icons.add), label: const Text('Add vehicle')),
    );
  }
}

/// Amenities people can book (clubhouse, hall…). Office can add and switch them on/off.
class AmenitiesScreen extends StatefulWidget {
  const AmenitiesScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<AmenitiesScreen> createState() => _AmenitiesScreenState();
}

class _AmenitiesScreenState extends State<AmenitiesScreen> {
  final listKey = GlobalKey<LoadingListState>();
  bool get isAdmin => widget.membership.role == 'society_admin';

  Future<void> addAmenity() async {
    final name = TextEditingController();
    final desc = TextEditingController();
    final go = await showFormSheet<bool>(context, title: 'Add an amenity', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: name, decoration: box('Name', hint: 'e.g. Clubhouse, Party hall')),
        fieldGap,
        TextField(controller: desc, maxLines: 2, decoration: box('Details (optional)', hint: 'e.g. Up to 50 guests')),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ));
    if (go != true || !mounted) return;
    if (name.text.trim().isEmpty) { showMessage(context, 'Enter a name'); return; }
    await attempt(context, () => Api.instance.post('/society/amenities', {
      'name': name.text.trim(), 'description': desc.text.trim().isEmpty ? null : desc.text.trim(),
    }), success: 'Amenity added.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Amenity booking')),
      body: LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/amenities')) as Map)['items'] as List,
        empty: isAdmin ? 'No amenities yet. Tap + to add one.' : 'No amenities to book yet.',
        itemBuilder: (context, a, refresh) => Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.meeting_room_outlined)),
            title: Text(a['name'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
            subtitle: a['description'] != null ? Text(a['description'] as String, style: TextStyle(color: Colors.grey.shade600, fontSize: 13)) : null,
            trailing: isAdmin
                ? Switch(value: a['isActive'] == true, onChanged: (on) async {
                    await attempt(context, () => Api.instance.patch('/society/amenities/${a['amenityId']}', {'isActive': on}));
                    refresh();
                  })
                : const Icon(Icons.chevron_right),
            onTap: a['isActive'] == true || !isAdmin
                ? () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => AmenityBookingScreen(membership: widget.membership, amenity: Map<String, dynamic>.from(a))));
                    refresh();
                  }
                : null,
          ),
        ),
      ),
      floatingActionButton: isAdmin
          ? FloatingActionButton.extended(onPressed: addAmenity, icon: const Icon(Icons.add), label: const Text('Add amenity'))
          : null,
    );
  }
}

/// Upcoming bookings for one amenity, and a form to book a date + slot.
class AmenityBookingScreen extends StatefulWidget {
  const AmenityBookingScreen({super.key, required this.membership, required this.amenity});
  final Membership membership;
  final Map<String, dynamic> amenity;
  @override
  State<AmenityBookingScreen> createState() => _AmenityBookingScreenState();
}

class _AmenityBookingScreenState extends State<AmenityBookingScreen> {
  final listKey = GlobalKey<LoadingListState>();
  bool get canBook => widget.membership.unitNumber != null;

  Future<void> book() async {
    if (!canBook) { showMessage(context, 'Only residents with a flat can book'); return; }
    DateTime date = DateTime.now();
    final note = TextEditingController();
    String slot = 'morning';
    final go = await showFormSheet<bool>(context, title: 'Book ${widget.amenity['name']}', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text('Date: ${isoDay(date)}'),
          onPressed: () async {
            final picked = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 120)));
            if (picked != null) setSheet(() => date = picked);
          },
        ),
        fieldGap,
        const Text('Slot'),
        Wrap(spacing: 8, children: [
          for (final e in _slots.entries)
            ChoiceChip(label: Text(e.value), selected: slot == e.key, onSelected: (_) => setSheet(() => slot = e.key)),
        ]),
        fieldGap,
        TextField(controller: note, decoration: box('Note (optional)', hint: 'e.g. Birthday party')),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Book')),
      ],
    ));
    if (go != true || !mounted) return;
    await attempt(context, () => Api.instance.post('/society/amenity-bookings', {
      'amenityId': widget.amenity['amenityId'], 'bookingDate': isoDay(date), 'slot': slot,
      'note': note.text.trim().isEmpty ? null : note.text.trim(),
    }), success: 'Booked.');
    listKey.currentState?.refresh();
  }

  Future<void> cancel(Map<String, dynamic> b) async {
    if (!await confirm(context, 'Cancel this booking?', yes: 'Cancel booking')) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.delete('/society/amenity-bookings/${b['bookingId']}'), success: 'Cancelled.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final office = widget.membership.isOffice;
    return Scaffold(
      appBar: AppBar(title: Text(widget.amenity['name'] as String? ?? 'Amenity')),
      body: LoadingList(
        key: listKey,
        header: const Padding(padding: EdgeInsets.fromLTRB(16, 12, 16, 0), child: Text('Upcoming bookings', style: TextStyle(fontWeight: FontWeight.bold))),
        load: () async => ((await Api.instance.get('/society/amenity-bookings?amenityId=${widget.amenity['amenityId']}')) as Map)['items'] as List,
        empty: 'No upcoming bookings. Tap “Book” to reserve a date.',
        itemBuilder: (context, b, refresh) {
          final mine = b['mine'] == true;
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.event_available)),
              title: Text('${shortDate(b['bookingDate'] as String?)} · ${_slots[b['slot']] ?? b['slot']}', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text([
                office || !mine ? 'Flat ${b['unitNumber']}' : 'Your booking',
                if (b['note'] != null) b['note'],
              ].whereType<String>().join(' · '), style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
              trailing: (mine || office) ? TextButton(onPressed: () => cancel(b), child: const Text('Cancel')) : null,
            ),
          );
        },
      ),
      floatingActionButton: canBook
          ? FloatingActionButton.extended(onPressed: book, icon: const Icon(Icons.add), label: const Text('Book'))
          : null,
    );
  }
}

/// Resident "More" tab: vehicles and amenity booking.
class ResidentMoreScreen extends StatelessWidget {
  const ResidentMoreScreen({super.key, required this.membership});
  final Membership membership;

  @override
  Widget build(BuildContext context) {
    Widget tile(IconData icon, String title, String subtitle, Widget screen) => Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ListTile(
            leading: CircleAvatar(child: Icon(icon)),
            title: Text(title, style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(subtitle, style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => screen)),
          ),
        );
    return ListView(padding: const EdgeInsets.only(top: 8, bottom: 88), children: [
      tile(Icons.directions_car_outlined, 'Vehicles & parking', 'Add your car or bike and parking slot', VehiclesScreen(membership: membership)),
      tile(Icons.meeting_room_outlined, 'Book an amenity', 'Clubhouse, hall and more', AmenitiesScreen(membership: membership)),
      tile(Icons.how_to_vote_outlined, 'Polls', 'Vote on society decisions', PollsScreen(membership: membership)),
    ]);
  }
}

/// Common society maintenance jobs, with a sensible repeat in days.
const _reminderTemplates = <String, int>{
  'Water tank cleaning': 180,
  'Drainage cleaning': 90,
  'Generator service': 90,
  'Lift service (AMC)': 30,
  'Fire safety renewal': 365,
  'Fire extinguisher refill': 365,
  'Pest control': 90,
  'Motor / pump service': 180,
};
const _intervalChoices = <String, int>{'Weekly': 7, 'Monthly': 30, 'Quarterly': 90, 'Half-yearly': 180, 'Yearly': 365};

String _everyLabel(int days) {
  for (final e in _intervalChoices.entries) {
    if (e.value == days) return e.key.toLowerCase();
  }
  return 'every $days days';
}

/// Office: recurring maintenance reminders (water tank, lift, fire safety…).
class RemindersScreen extends StatefulWidget {
  const RemindersScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<RemindersScreen> createState() => _RemindersScreenState();
}

class _RemindersScreenState extends State<RemindersScreen> {
  final listKey = GlobalKey<LoadingListState>();

  Future<void> addOrEdit([Map<String, dynamic>? existing]) async {
    final title = TextEditingController(text: existing?['title'] as String? ?? '');
    final notes = TextEditingController(text: existing?['notes'] as String? ?? '');
    int every = (existing?['intervalDays'] as int?) ?? 90;
    DateTime due = existing != null ? (DateTime.tryParse('${existing['nextDue']}') ?? DateTime.now()) : DateTime.now().add(const Duration(days: 7));
    final go = await showFormSheet<bool>(context, title: existing == null ? 'New reminder' : 'Edit reminder', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (existing == null) ...[
          const Text('Common jobs (tap to fill):', style: TextStyle(color: Colors.black54)),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 4, children: [
            for (final e in _reminderTemplates.entries)
              ActionChip(label: Text(e.key), onPressed: () => setSheet(() { title.text = e.key; every = e.value; })),
          ]),
          fieldGap,
        ],
        TextField(controller: title, decoration: box('What needs doing?', hint: 'e.g. Water tank cleaning')),
        fieldGap,
        const Text('Repeat every'),
        Wrap(spacing: 8, children: [
          for (final e in _intervalChoices.entries)
            ChoiceChip(label: Text(e.value == every ? e.key : e.key), selected: every == e.value, onSelected: (_) => setSheet(() => every = e.value)),
        ]),
        fieldGap,
        OutlinedButton.icon(
          icon: const Icon(Icons.event),
          label: Text('${existing == null ? 'First due' : 'Next due'}: ${isoDay(due)}'),
          onPressed: () async {
            final picked = await showDatePicker(context: ctx, initialDate: due, firstDate: DateTime.now().subtract(const Duration(days: 365)), lastDate: DateTime.now().add(const Duration(days: 1825)));
            if (picked != null) setSheet(() => due = picked);
          },
        ),
        fieldGap,
        TextField(controller: notes, decoration: box('Notes (optional)', hint: 'e.g. Call AMC vendor')),
        fieldGap,
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save')),
      ],
    ));
    if (go != true || !mounted) return;
    if (title.text.trim().isEmpty) { showMessage(context, 'Enter what needs doing'); return; }
    final body = {
      'title': title.text.trim(), 'intervalDays': every, 'nextDue': isoDay(due),
      'notes': notes.text.trim().isEmpty ? null : notes.text.trim(),
    };
    await attempt(context, () => existing == null
        ? Api.instance.post('/society/reminders', body)
        : Api.instance.patch('/society/reminders/${existing['reminderId']}', body), success: 'Saved.');
    listKey.currentState?.refresh();
  }

  Future<void> markDone(Map<String, dynamic> r) async {
    if (!await confirm(context, 'Mark "${r['title']}" done today?', body: 'The next reminder will be set ${_everyLabel(r['intervalDays'] as int)} from today.', yes: 'Done')) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.patch('/society/reminders/${r['reminderId']}/done'), success: 'Done. Next reminder set.');
    listKey.currentState?.refresh();
  }

  Future<void> stopReminding(Map<String, dynamic> r) async {
    if (!await confirm(context, 'Stop reminding for "${r['title']}"?', yes: 'Stop')) return;
    if (!mounted) return;
    await attempt(context, () => Api.instance.patch('/society/reminders/${r['reminderId']}', {'isActive': false}), success: 'Stopped.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Maintenance reminders')),
      body: LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/reminders')) as Map)['items'] as List,
        empty: 'No reminders yet. Tap + to add water-tank cleaning, lift service and more.',
        itemBuilder: (context, r, refresh) {
          final days = (r['daysLeft'] as num?)?.toInt() ?? 0;
          final overdue = days < 0;
          final soon = days >= 0 && days <= 7;
          final color = overdue ? Colors.red : soon ? Colors.orange.shade800 : Colors.green.shade700;
          final when = overdue ? '${-days} day${days == -1 ? '' : 's'} overdue' : days == 0 ? 'Due today' : 'Due in $days day${days == 1 ? '' : 's'}';
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Icon(overdue ? Icons.error : Icons.event_repeat, color: color),
                  const SizedBox(width: 8),
                  Expanded(child: Text(r['title'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                  PopupMenuButton<String>(
                    onSelected: (v) { if (v == 'edit') addOrEdit(Map<String, dynamic>.from(r)); if (v == 'stop') stopReminding(Map<String, dynamic>.from(r)); },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'edit', child: Text('Edit')),
                      PopupMenuItem(value: 'stop', child: Text('Stop reminding', style: TextStyle(color: Colors.red))),
                    ],
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.only(left: 32),
                  child: Text('$when · ${shortDate(r['nextDue'] as String?)} · repeats ${_everyLabel(r['intervalDays'] as int)}',
                      style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 13)),
                ),
                if (r['notes'] != null) Padding(padding: const EdgeInsets.only(left: 32, top: 2), child: Text(r['notes'] as String, style: TextStyle(color: Colors.grey.shade600, fontSize: 13))),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(onPressed: () => markDone(Map<String, dynamic>.from(r)), icon: const Icon(Icons.check_circle_outline), label: const Text('Mark done')),
                ),
              ]),
            ),
          );
        },
      ),
      floatingActionButton: FloatingActionButton.extended(onPressed: () => addOrEdit(), icon: const Icon(Icons.add), label: const Text('Add reminder')),
    );
  }
}

/// Polls / voting. Office creates polls; residents cast one vote per flat; everyone sees results.
class PollsScreen extends StatefulWidget {
  const PollsScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<PollsScreen> createState() => _PollsScreenState();
}

class _PollsScreenState extends State<PollsScreen> {
  final listKey = GlobalKey<LoadingListState>();
  bool get isOffice => widget.membership.isOffice;
  bool get canVote => widget.membership.unitNumber != null;

  Future<void> createPoll() async {
    final question = TextEditingController();
    final options = [TextEditingController(), TextEditingController()];
    final go = await showFormSheet<bool>(context, title: 'New poll', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(controller: question, decoration: box('Question', hint: 'e.g. Repaint the building this year?')),
        fieldGap,
        const Text('Options'),
        for (var i = 0; i < options.length; i++)
          Padding(padding: const EdgeInsets.only(top: 6), child: TextField(controller: options[i], decoration: box('Option ${i + 1}'))),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: options.length >= 10 ? null : () => setSheet(() => options.add(TextEditingController())),
            icon: const Icon(Icons.add), label: const Text('Add option'),
          ),
        ),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Create poll')),
      ],
    ));
    if (go != true || !mounted) return;
    final labels = [for (final o in options) o.text.trim()]..removeWhere((o) => o.isEmpty);
    if (question.text.trim().isEmpty) { showMessage(context, 'Enter the question'); return; }
    if (labels.length < 2) { showMessage(context, 'Add at least two options'); return; }
    await attempt(context, () => Api.instance.post('/society/polls', {'question': question.text.trim(), 'options': labels}), success: 'Poll created.');
    listKey.currentState?.refresh();
  }

  Future<void> vote(String pollId, String optionId) async {
    await attempt(context, () => Api.instance.post('/society/polls/$pollId/vote', {'optionId': optionId}), success: 'Vote recorded.');
    listKey.currentState?.refresh();
  }

  Future<void> setClosed(String pollId, bool closed) async {
    await attempt(context, () => Api.instance.patch('/society/polls/$pollId', {'isClosed': closed}), success: closed ? 'Poll closed.' : 'Poll reopened.');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Polls')),
      body: LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/polls')) as Map)['items'] as List,
        empty: isOffice ? 'No polls yet. Tap + to ask the residents something.' : 'No polls right now.',
        itemBuilder: (context, p, refresh) {
          final closed = p['isClosed'] == true;
          final voted = p['voted'] == true;
          final total = (p['totalVotes'] as num?)?.toInt() ?? 0;
          // Show results once this flat has voted, or the poll is closed, or you're the office.
          final showResults = voted || closed || isOffice;
          final options = (p['options'] as List?) ?? const [];
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Expanded(child: Text(p['question'] as String? ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                  if (closed) const Chip(label: Text('Closed'), visualDensity: VisualDensity.compact),
                ]),
                const SizedBox(height: 8),
                for (final raw in options) ...[
                  Builder(builder: (context) {
                    final o = raw as Map;
                    final votes = (o['votes'] as num?)?.toInt() ?? 0;
                    final pct = total == 0 ? 0.0 : votes / total;
                    final mine = o['mine'] == true;
                    if (showResults) {
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Row(children: [
                            Expanded(child: Text('${o['label']}${mine ? '  ✓' : ''}', style: TextStyle(fontWeight: mine ? FontWeight.bold : FontWeight.normal))),
                            Text('$votes · ${(pct * 100).round()}%', style: TextStyle(color: Colors.grey.shade700, fontSize: 13)),
                          ]),
                          const SizedBox(height: 4),
                          ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: pct, minHeight: 8, backgroundColor: Colors.grey.shade200)),
                        ]),
                      );
                    }
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: OutlinedButton(
                        onPressed: (closed || !canVote) ? null : () => vote(p['pollId'] as String, o['optionId'] as String),
                        child: Align(alignment: Alignment.centerLeft, child: Text(o['label'] as String)),
                      ),
                    );
                  }),
                ],
                Row(children: [
                  Text('$total vote${total == 1 ? '' : 's'}', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                  const Spacer(),
                  if (!canVote && !isOffice && !closed) Text('Link your flat to vote', style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                  if (isOffice) TextButton(onPressed: () => setClosed(p['pollId'] as String, !closed), child: Text(closed ? 'Reopen' : 'Close')),
                ]),
              ]),
            ),
          );
        },
      ),
      floatingActionButton: isOffice
          ? FloatingActionButton.extended(onPressed: createPoll, icon: const Icon(Icons.add), label: const Text('New poll'))
          : null,
    );
  }
}

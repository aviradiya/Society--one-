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
    ]);
  }
}

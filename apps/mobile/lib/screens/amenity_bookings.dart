import 'package:flutter/material.dart';
import '../api.dart';
import '../localization.dart';
import '../widgets.dart';
import 'office/office_widgets.dart' show box, showFormSheet;

class AmenityBookingsScreen extends StatefulWidget {
  const AmenityBookingsScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<AmenityBookingsScreen> createState() => _AmenityBookingsScreenState();
}
class _AmenityBookingsScreenState extends State<AmenityBookingsScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> items = [];
  bool get isAdmin => widget.membership.role == 'society_admin';
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    if (!mounted) return;
    setState(() { loading = true; error = null; });
    try {
      final data = jsonMap(await Api.instance.get('/amenity-bookings'));
      if (mounted) setState(() { items = jsonItems(data); loading = false; });
    } catch (e) { if (mounted) setState(() { error = friendlyError(e); loading = false; }); }
  }
  Future<void> book() async {
    final amenity = TextEditingController(text: 'Club House');
    final purpose = TextEditingController(), flat = TextEditingController(text: widget.membership.unitNumber ?? ''), resident = TextEditingController(text: widget.membership.name ?? '');
    try {
    var date = DateTime.now().add(const Duration(days: 1));
    final ok = await showFormSheet<bool>(context, title: 'Book amenity', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: amenity, decoration: box('Amenity name', hint: 'Club House / Common Plot')),
        OutlinedButton.icon(onPressed: () async { final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365))); if (d != null && ctx.mounted) setSheet(() => date = d); }, icon: const Icon(Icons.calendar_month), label: Text('Date: ${date.day}/${date.month}/${date.year}')),
        TextField(controller: purpose, maxLines: 3, decoration: box('Purpose')),
        TextField(controller: flat, decoration: box(tr(context, 'Flat number'))),
        TextField(controller: resident, decoration: box('Resident name')),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Submit booking')),
      ],
    ));
    if (ok != true || !mounted) return;
    if (amenity.text.trim().isEmpty || purpose.text.trim().isEmpty || flat.text.trim().isEmpty || resident.text.trim().isEmpty) { showMessage(context, 'Complete all booking details'); return; }
    final d = '${date.year.toString().padLeft(4, '0')}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';
    final saved = await attempt(context, () => Api.instance.post('/amenity-bookings', {'amenityName': amenity.text.trim(), 'bookingDate': d, 'purpose': purpose.text.trim(), 'flatNumber': flat.text.trim(), 'residentName': resident.text.trim()}), success: 'Booking request submitted.');
    if (saved) load();
    } finally {
      disposeLater([amenity, purpose, flat, resident]);
    }
  }
  Future<void> review(Map<String, dynamic> booking, String action) async {
    final ok = await attempt(context, () => Api.instance.patch('/amenity-bookings/${booking['bookingId']}/${action.toLowerCase()}'), success: action == 'Approve' ? 'Booking approved.' : 'Booking rejected.');
    if (ok) load();
  }
  Color statusColor(String status) => status == 'APPROVED' ? Colors.green : status == 'REJECTED' ? Colors.red : Colors.orange;
  @override
  Widget build(BuildContext context) => Scaffold(
    body: RefreshIndicator(onRefresh: load, child: loading ? const Center(child: CircularProgressIndicator()) : error != null
      ? ListView(children: [Padding(padding: const EdgeInsets.all(20), child: Text(error!))])
      : items.isEmpty ? ListView(children: const [SizedBox(height: 80), Center(child: Text('No amenity bookings yet.'))])
      : ListView.builder(padding: const EdgeInsets.only(bottom: 100), itemCount: items.length, itemBuilder: (ctx, i) {
        final b = items[i], status = jsonText(b['status']) ?? 'PENDING';
        return Card(margin: const EdgeInsets.fromLTRB(12, 8, 12, 0), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [Expanded(child: Text(jsonText(b['amenityName']) ?? '', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))), Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5), decoration: BoxDecoration(color: statusColor(status).withValues(alpha: .12), borderRadius: BorderRadius.circular(20)), child: Text(status, style: TextStyle(color: statusColor(status), fontWeight: FontWeight.bold, fontSize: 11)))]),
          const SizedBox(height: 6),
          Text('Date: ${shortDate(jsonText(b['bookingDate']))} · Flat ${b['flatNumber']} · ${b['residentName']}'),
          Text(jsonText(b['purpose']) ?? ''),
          if (isAdmin && status == 'PENDING') ...[
            const SizedBox(height: 10),
            Row(children: [Expanded(child: FilledButton(onPressed: () => review(b, 'Approve'), child: const Text('Approve'))), const SizedBox(width: 8), Expanded(child: OutlinedButton(onPressed: () => review(b, 'Reject'), child: const Text('Reject')))]),
          ],
        ])));
      })),
    floatingActionButton: SafeArea(child: Padding(padding: const EdgeInsets.only(bottom: 8), child: FloatingActionButton.extended(heroTag: 'amenity-book', onPressed: book, icon: const Icon(Icons.add), label: const Text('Book Amenity')))),
  );
}

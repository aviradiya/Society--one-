import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';

/// Lets the home screen refresh the gate list when a push arrives.
final gateRefresh = ValueNotifier<int>(0);

/// Guard: record anyone at the gate with a photo, wait for the flat's OK, then let them in.
class GateScreen extends StatefulWidget {
  const GateScreen({super.key});
  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  final listKey = GlobalKey<LoadingListState>();
  List<Map<String, dynamic>> units = [];
  Timer? timer;

  @override
  void initState() {
    super.initState();
    _loadUnits();
    // Keep waiting visitors' status fresh even if a push is missed.
    timer = Timer.periodic(const Duration(seconds: 10), (_) => listKey.currentState?.refresh());
    gateRefresh.addListener(_refresh);
  }

  @override
  void dispose() {
    timer?.cancel();
    gateRefresh.removeListener(_refresh);
    super.dispose();
  }

  void _refresh() => listKey.currentState?.refresh();

  Future<void> _searchVehicles() async {
    final query = await askText(context, 'Search vehicles', hint: 'Vehicle number, flat or owner name');
    if (query == null || query.trim().isEmpty || !mounted) return;
    try {
      final data = await Api.instance.get('/vehicles?search=${Uri.encodeQueryComponent(query.trim())}') as Map;
      final items = (data['items'] as List? ?? []).map((e) => Map<String,dynamic>.from(e as Map)).toList();
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Vehicle Directory'),
        content: SizedBox(width: double.maxFinite, child: items.isEmpty
          ? const Text('No vehicles found.')
          : ListView(shrinkWrap: true, children: [for (final v in items) ListTile(
              leading: Icon(v['vehicleType'] == 'CAR' ? Icons.directions_car : v['vehicleType'] == 'BIKE' ? Icons.two_wheeler : Icons.electric_car),
              title: Text('${v['vehicleNumber']}', style: const TextStyle(fontWeight: FontWeight.bold)),
              subtitle: Text('Flat ${v['flatNumber']} · ${v['ownerName']}'),
              trailing: IconButton(icon: const Icon(Icons.call, color: Colors.green), onPressed: () async {
                final uri = Uri(scheme: 'tel', path: v['phoneNumber']?.toString() ?? '');
                if (await canLaunchUrl(uri)) await launchUrl(uri);
              }),
            )])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close'))],
      ));
    } catch (e) { if (mounted) showMessage(context, 'Could not search vehicles: $e'); }
  }

  Future<void> _loadUnits() async {
    try {
      // Directory = every active flat (the paged list stops at 100, so big societies lost flats here).
      final data = await Api.instance.get('/society/units/directory') as Map;
      if (!mounted) return;
      setState(() => units = [for (final u in data['items'] as List) Map<String, dynamic>.from(u as Map)]);
    } catch (e) {
      if (mounted) showMessage(context, 'Could not load flats: $e');
    }
  }

  Future<void> newVisitor() async {
    final name = TextEditingController();
    final phone = TextEditingController(text: '+91');
    final purpose = TextEditingController();
    final vehicle = TextEditingController();
    String? unitId;
    String type = 'guest';
    Uint8List? photo;
    bool sending = false;

    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true, useSafeArea: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        Future<void> takePhoto() async {
          final shot = await ImagePicker().pickImage(source: ImageSource.camera, maxWidth: 1024, imageQuality: 60, preferredCameraDevice: CameraDevice.rear);
          if (shot == null) return;
          final bytes = await shot.readAsBytes();
          setSheet(() => photo = bytes);
        }

        Future<void> send() async {
          final number = normalizePhone(phone.text);
          if (name.text.trim().isEmpty) return showMessage(ctx, 'Enter the name');
          if (!RegExp(r'^\+[1-9]\d{9,14}$').hasMatch(number)) return showMessage(ctx, 'Enter a 10-digit mobile number');
          if (unitId == null) return showMessage(ctx, 'Choose the flat / house number');
          setSheet(() => sending = true);
          final ok = await attempt(ctx, () async {
            final body = {
              'visitorName': name.text.trim(), 'phone': number, 'purpose': purpose.text.trim().isEmpty ? type[0].toUpperCase() + type.substring(1) : purpose.text.trim(),
              'unitId': unitId!, 'visitorType': type, 'vehicleNumber': vehicle.text.trim(),
            };
            if (photo == null) {
              await Api.instance.post('/society/visitors', body);
            } else {
              await Api.instance.postWithPhoto('/society/visitors', body, photo!);
            }
          });
          if (ok && ctx.mounted) {
            Navigator.pop(ctx, true);
          } else {
            setSheet(() => sending = false);
          }
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, sheetBottom(ctx) + 20),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Row(children: [Icon(Icons.security, color: Color(0xFF1E40AF)), SizedBox(width: 8), Text('Security Gate · New Visitor Entry', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))]),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: takePhoto,
              child: Container(
                height: 160,
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
                child: photo == null
                    ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.photo_camera, size: 48), Text('Tap to add a photo (optional)')])
                    : ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo!, fit: BoxFit.cover, width: double.infinity)),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: sending ? null : takePhoto,
              icon: const Icon(Icons.camera_alt),
              label: Text(photo == null ? 'Take Photo' : 'Retake Photo'),
            ),
            TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Name *')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Mobile number *')),
            const Text('Purpose', style: TextStyle(fontWeight: FontWeight.w600)),
            Wrap(spacing: 8, children: [
              for (final item in const {'guest': 'Guest', 'delivery': 'Delivery', 'cab': 'Cab', 'service': 'Service'}.entries)
                ChoiceChip(label: Text(item.value), selected: type == item.key, onSelected: (_) => setSheet(() => type = item.key)),
            ]),
            TextField(controller: purpose, decoration: const InputDecoration(labelText: 'Purpose details (optional)')),
            TextField(controller: vehicle, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Vehicle No. (optional)')),
            DropdownButtonFormField<String>(
              initialValue: unitId, isExpanded: true, decoration: const InputDecoration(labelText: 'Flat / house number *'),
              items: [for (final u in units) DropdownMenuItem(value: u['unitId'] as String, child: Text(u['unitNumber'] as String))],
              onChanged: (v) => setSheet(() => unitId = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: sending ? null : send,
              icon: const Icon(Icons.send),
              label: Padding(padding: const EdgeInsets.all(12), child: Text(sending ? 'Sending…' : 'Send to flat owner')),
            ),
          ])),
        );
      }),
    );
    if (saved == true && mounted) {
      showMessage(context, 'Sent to the flat owner. Let them in only after approval.');
      _refresh();
    }
  }

  Future<void> checkPass() async {
    final code = await askText(context, 'Guest pass code (6 digits)', keyboard: TextInputType.number);
    if (code == null || code.isEmpty || !mounted) return;
    final name = await askText(context, 'Guest name');
    if (name == null || name.isEmpty || !mounted) return;
    final ok = await attempt(context, () => Api.instance.post('/society/visitors/passes/redeem', {'code': code, 'visitorName': name}),
        success: '✅ Valid pass. Let the guest in.');
    if (ok) _refresh();
  }

  Future<void> markExit(String id, {bool sentAway = false}) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/exit'), success: sentAway ? 'Recorded as sent back' : 'Exit recorded');
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/visitors/today')) as Map)['items'] as List,
        // The server shows the last 24 hours only, so forgotten exits don't pile up.
        empty: 'No gate entries recorded today.',
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _searchVehicles, icon: const Icon(Icons.directions_car_outlined), label: const Text('Search Vehicles'))),
              const SizedBox(width: 8),
              IconButton(tooltip: 'Refresh today’s entries', onPressed: _refresh, icon: const Icon(Icons.refresh)),
            ]),
            OutlinedButton.icon(onPressed: checkPass, icon: const Icon(Icons.pin), label: const Text('Check guest pass code')),
          ]),
        ),
        itemBuilder: (context, v, refresh) {
          final status = v['approvalStatus'] as String;
          final (Color color, String label) = switch (status) {
            'approved' => (Colors.green, '✅ Approved: let them in'),
            'rejected' => (Colors.red, '❌ Denied: do not let them in'),
            _ => (Colors.orange, '⏳ Waiting for the flat owner'),
          };
          return Card(
            margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: color, width: 2)),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                v['hasPhoto'] == true ? VisitorPhoto(visitorId: v['visitorId'] as String, size: 64) : const CircleAvatar(radius: 32, child: Icon(Icons.person)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${v['visitorName']} → ${v['unitNumber'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  Text('${visitorTypeLabels[v['visitorType']] ?? ''} · ${v['purpose'] ?? ''}'),
                  const SizedBox(height: 4),
                  Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => markExit(v['visitorId'] as String, sentAway: status == 'rejected'),
                      child: Text(status == 'rejected' ? 'Sent back' : 'Mark exit'),
                    ),
                  ),
                ])),
              ]),
            ),
          );
        },
      ),
      Positioned(right: 16, bottom: 16 + MediaQuery.paddingOf(context).bottom, child: FloatingActionButton.extended(onPressed: newVisitor, icon: const Icon(Icons.person_add), label: const Text('New entry'))),
    ]);
  }
}

/// Explicit name for the dedicated security-only gate screen.
typedef GuardGateScreen = GateScreen;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';
import '../localization.dart';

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
    final query = await askText(context, tr(context, 'Search vehicles'), hint: tr(context, 'Vehicle number, flat or owner name'));
    if (query == null || query.trim().isEmpty || !mounted) return;
    try {
      final data = await Api.instance.get('/vehicles?search=${Uri.encodeQueryComponent(query.trim())}') as Map;
      final items = (data['items'] as List? ?? []).map((e) => Map<String,dynamic>.from(e as Map)).toList();
      if (!mounted) return;
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'Vehicle Directory')),
        content: SizedBox(width: double.maxFinite, child: items.isEmpty
          ? Text(tr(ctx, 'No vehicles found.'))
          : ListView(shrinkWrap: true, children: [for (final v in items) ListTile(
              leading: Icon(v['vehicleType'] == 'CAR' ? Icons.directions_car : v['vehicleType'] == 'BIKE' ? Icons.two_wheeler : Icons.electric_car),
              title: Align(alignment: Alignment.centerLeft, child: PlateBadge('${v['vehicleNumber']}')),
              subtitle: Text('${tr(ctx, 'Flat')} ${v['flatNumber']} · ${v['ownerName']}'),
              trailing: IconButton(icon: const Icon(Icons.call, color: Colors.green), onPressed: () async {
                final uri = Uri(scheme: 'tel', path: v['phoneNumber']?.toString() ?? '');
                if (await canLaunchUrl(uri)) await launchUrl(uri);
              }),
            )])),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'Close')))],
      ));
    } catch (e) { if (mounted) showMessage(context, '${tr(context, 'Could not search vehicles')}: $e'); }
  }

  Future<void> _loadUnits() async {
    try {
      // Directory = every active flat (the paged list stops at 100, so big societies lost flats here).
      final data = await Api.instance.get('/society/units/directory') as Map;
      if (!mounted) return;
      setState(() => units = [for (final u in data['items'] as List) Map<String, dynamic>.from(u as Map)]);
    } catch (e) {
      if (mounted) showMessage(context, '${tr(context, 'Could not load flats')}: $e');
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
          if (name.text.trim().isEmpty) return showMessage(ctx, tr(ctx, 'Enter the name'));
          if (!RegExp(r'^\+[1-9]\d{9,14}$').hasMatch(number)) return showMessage(ctx, tr(ctx, 'Enter a 10-digit mobile number'));
          if (unitId == null) return showMessage(ctx, tr(ctx, 'Choose the flat / house number'));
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
            Row(children: [const Icon(Icons.security, color: Color(0xFF0B3B2E)), const SizedBox(width: 8), Expanded(child: Text(tr(ctx, 'Security Gate · New Visitor Entry'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))]),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: takePhoto,
              child: Container(
                height: 160,
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
                child: photo == null
                    ? Column(mainAxisAlignment: MainAxisAlignment.center, children: [const Icon(Icons.photo_camera, size: 48), Text(tr(ctx, 'Tap to add a photo (optional)'))])
                    : ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo!, fit: BoxFit.cover, width: double.infinity)),
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: sending ? null : takePhoto,
              icon: const Icon(Icons.camera_alt),
              label: Text(tr(ctx, photo == null ? 'Take Photo' : 'Retake Photo')),
            ),
            TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr(ctx, 'Name *'))),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr(ctx, 'Mobile number *'))),
            Text(tr(ctx, 'Purpose'), style: const TextStyle(fontWeight: FontWeight.w600)),
            Wrap(spacing: 8, children: [
              for (final item in const {'guest': 'Guest', 'delivery': 'Delivery', 'cab': 'Cab', 'service': 'Service'}.entries)
                ChoiceChip(label: Text(tr(ctx, item.value)), selected: type == item.key, onSelected: (_) => setSheet(() => type = item.key)),
            ]),
            TextField(controller: purpose, decoration: InputDecoration(labelText: tr(ctx, 'Purpose details (optional)'))),
            TextField(controller: vehicle, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr(ctx, 'Vehicle No. (optional)'))),
            DropdownButtonFormField<String>(
              initialValue: unitId, isExpanded: true, decoration: InputDecoration(labelText: tr(ctx, 'Flat / house number *')),
              items: [for (final u in units) DropdownMenuItem(value: u['unitId'] as String, child: Text(u['unitNumber'] as String))],
              onChanged: (v) => setSheet(() => unitId = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: sending ? null : send,
              icon: const Icon(Icons.send),
              label: Padding(padding: const EdgeInsets.all(12), child: Text(tr(ctx, sending ? 'Sending…' : 'Send to flat owner'))),
            ),
          ])),
        );
      }),
    );
    if (saved == true && mounted) {
      showMessage(context, tr(context, 'Sent to the flat owner. Let them in only after approval.'));
      _refresh();
    }
  }

  Future<void> checkPass() async {
    final choice = await showModalBottomSheet<String>(
      context: context, showDragHandle: true,
      builder: (ctx) => SafeArea(child: Column(mainAxisSize: MainAxisSize.min, children: [
        ListTile(title: Text(tr(ctx, 'Verify QR / Pass Code'), style: const TextStyle(fontWeight: FontWeight.bold))),
        ListTile(leading: const Icon(Icons.qr_code_scanner), title: Text(tr(ctx, 'Scan visitor QR code')), onTap: () => Navigator.pop(ctx, 'scan')),
        ListTile(leading: const Icon(Icons.pin), title: Text(tr(ctx, 'Enter 6-digit pass code')), onTap: () => Navigator.pop(ctx, 'manual')),
        const SizedBox(height: 8),
      ])),
    );
    if (!mounted || choice == null) return;
    String? code;
    if (choice == 'scan') {
      final raw = await showDialog<String>(
        context: context,
        builder: (ctx) => Dialog(
          insetPadding: const EdgeInsets.all(16),
          child: SizedBox(height: 420, child: Column(children: [
            Padding(padding: const EdgeInsets.all(12), child: Text(tr(ctx, 'Scan Visitor QR'), style: const TextStyle(fontWeight: FontWeight.bold))),
            Expanded(child: MobileScanner(onDetect: (capture) {
              if (capture.barcodes.isEmpty) return;
              final rawValue = capture.barcodes.first.rawValue;
              if (rawValue != null && ctx.mounted) Navigator.pop(ctx, rawValue);
            })),
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'Cancel'))),
          ])),
        ),
      );
      if (raw == null) return;
      try {
        final decoded = raw.trim().startsWith('{') ? jsonDecode(raw) as Map : null;
        code = (decoded?['passCode'] ?? raw).toString().trim();
      } catch (_) { code = raw.trim(); }
    } else {
      code = await askText(context, tr(context, 'Enter 6-digit pass code'), keyboard: TextInputType.number);
    }
    if (code == null || !mounted) return;
    code = code!.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      showMessage(context, tr(context, 'Enter or scan a valid 6-digit pass code'));
      return;
    }
    try {
      final result = Map<String, dynamic>.from(await Api.instance.post('/visitors/verify-pass', {'passCode': code}) as Map);
      if (!mounted) return;
      final flat = result['flatNumber']?.toString() ?? '';
      await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.check_circle, color: Colors.green, size: 52),
        title: Text(tr(ctx, 'Entry Approved'), style: const TextStyle(color: Colors.green, fontWeight: FontWeight.bold)),
        content: Text('${result['visitorName'] ?? tr(ctx, 'Visitor')}\n${tr(ctx, 'Entry Approved')} — ${tr(ctx, 'Flat')} $flat', textAlign: TextAlign.center),
        actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'Done')))],
      ));
      _refresh();
    } catch (e) {
      if (mounted) showMessage(context, '${tr(context, 'Pass verification failed')}: $e');
    }
  }

  Future<void> markExit(String id, {bool sentAway = false}) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/exit'), success: tr(context, sentAway ? 'Recorded as sent back' : 'Exit recorded'));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/visitors/today')) as Map)['items'] as List,
        // The server shows the last 24 hours only, so forgotten exits don't pile up.
        empty: tr(context, 'No gate entries recorded today.'),
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              Expanded(child: OutlinedButton.icon(onPressed: _searchVehicles, icon: const Icon(Icons.directions_car_outlined), label: Text(tr(context, 'Search Vehicles')))),
              const SizedBox(width: 8),
              IconButton(tooltip: tr(context, 'Refresh today’s entries'), onPressed: _refresh, icon: const Icon(Icons.refresh)),
            ]),
            FilledButton.icon(onPressed: checkPass, icon: const Icon(Icons.qr_code_scanner), label: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(tr(context, 'Verify QR / Pass Code')))),
          ]),
        ),
        itemBuilder: (context, v, refresh) {
          final status = v['approvalStatus'] as String;
          final (Color color, String label) = switch (status) {
            'approved' => (Colors.green, '✅ ${tr(context, 'Approved: let them in')}'),
            'rejected' => (Colors.red, '❌ ${tr(context, 'Denied: do not let them in')}'),
            _ => (Colors.orange, '⏳ ${tr(context, 'Waiting for the flat owner')}'),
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
                  Text('${tr(context, visitorTypeLabels[v['visitorType']] ?? '')} · ${v['purpose'] ?? ''}'),
                  const SizedBox(height: 4),
                  Text(label, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () => markExit(v['visitorId'] as String, sentAway: status == 'rejected'),
                      child: Text(tr(context, status == 'rejected' ? 'Sent back' : 'Mark exit')),
                    ),
                  ),
                ])),
              ]),
            ),
          );
        },
      ),
      Positioned(right: 16, bottom: 16 + MediaQuery.paddingOf(context).bottom, child: FloatingActionButton.extended(onPressed: newVisitor, icon: const Icon(Icons.person_add), label: Text(tr(context, 'New entry')))),
    ]);
  }
}

/// Explicit name for the dedicated security-only gate screen.
typedef GuardGateScreen = GateScreen;

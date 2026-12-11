import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api.dart';
import '../visitor_widgets.dart';
import '../theme.dart';
import '../widgets.dart';
import '../localization.dart';

/// Lets the home screen refresh the gate list when a push arrives.
final gateRefresh = ValueNotifier<int>(0);

/// Guard: record anyone at the gate with a photo, wait for the flat's OK, then let them in.
class GateScreen extends StatefulWidget {
  const GateScreen({super.key, this.scanner});

  /// Opens the camera and returns the scanned QR text. Tests pass a fake camera.
  @visibleForTesting
  final Future<String?> Function(BuildContext context)? scanner;
  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  final listKey = GlobalKey<LoadingListState>();
  List<Map<String, dynamic>> units = [];
  Timer? timer;
  /// A pass is being checked: further scans / codes wait, so one QR is never sent twice.
  bool _verifying = false;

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
      final data = jsonMap(await Api.instance.get('/vehicles?search=${Uri.encodeQueryComponent(query.trim())}'));
      final items = jsonItems(data);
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
    } catch (e) { if (mounted) showMessage(context, '${tr(context, 'Could not search vehicles')}: ${friendlyError(e)}'); }
  }

  Future<void> _loadUnits() async {
    try {
      // Directory = every active flat (the paged list stops at 100, so big societies lost flats here).
      final data = jsonMap(await Api.instance.get('/society/units/directory'));
      if (!mounted) return;
      setState(() => units = [for (final u in jsonItems(data)) if (u['unitId'] is String) Map<String, dynamic>.from(u)]);
    } catch (e) {
      if (mounted) showMessage(context, '${tr(context, 'Could not load flats')}: ${friendlyError(e)}');
    }
  }

  Future<void> newVisitor() async {
    final name = TextEditingController();
    final phone = TextEditingController(text: '+91');
    final purpose = TextEditingController();
    final vehicle = TextEditingController();
    try {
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
            Row(children: [const Icon(Icons.security, color: Color(0xFF8C4A27)), const SizedBox(width: 8), Expanded(child: Text(tr(ctx, 'Security Gate · New Visitor Entry'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)))]),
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
              items: [for (final u in units) DropdownMenuItem(value: u['unitId'] as String, child: Text('${u['unitNumber'] ?? ''}'))],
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
    } finally {
      disposeLater([name, phone, purpose, vehicle]);
    }
  }

  /// Guard taps "Scan Guest QR": camera opens, the first DigiNest pass QR is verified right away.
  Future<void> scanPass() async {
    if (_verifying) return;
    final scanner = widget.scanner;
    final raw = scanner != null
        ? await scanner(context)
        : await Navigator.push<String>(context, MaterialPageRoute(builder: (_) => const GuestQrScanPage()));
    if (raw == null || !mounted) return;
    final code = passCodeFromQr(raw);
    if (code == null) {
      await _showPassResult(error: tr(context, 'Not a DigiNest pass QR code'));
      return;
    }
    await _verifyCode(code);
  }

  /// Fallback: type the 6-digit code the guest shows or reads out.
  Future<void> enterPassCode() async {
    final typed = await askText(context, tr(context, 'Enter 6-digit pass code'), keyboard: TextInputType.number);
    if (typed == null || !mounted) return;
    final code = typed.replaceAll(RegExp(r'\s'), '');
    if (!RegExp(r'^\d{6}$').hasMatch(code)) {
      showMessage(context, tr(context, 'Enter or scan a valid 6-digit pass code'));
      return;
    }
    await _verifyCode(code);
  }

  Future<void> _verifyCode(String code) async {
    // Rapid duplicate camera callbacks / double taps: only the first check goes to the server.
    if (_verifying) return;
    _verifying = true;
    try {
      final result = Map<String, dynamic>.from(jsonMap(await Api.instance.post('/visitors/verify-pass', {'passCode': code})));
      if (!mounted) return;
      _refresh();
      await _showPassResult(result: result);
    } on ApiException catch (e) {
      if (mounted) await _showPassResult(error: e.message);
    } catch (e) {
      if (mounted) await _showPassResult(error: '${tr(context, 'Pass verification failed')}: ${friendlyError(e)}');
    } finally {
      _verifying = false;
    }
  }

  Future<void> _showPassResult({Map<String, dynamic>? result, String? error}) async {
    final ok = result != null;
    final r = result ?? const <String, dynamic>{};
    await showDialog<void>(context: context, builder: (ctx) => AlertDialog(
      icon: Icon(ok ? Icons.check_circle : Icons.cancel, color: ok ? Colors.green : Colors.red, size: 56),
      title: Text(tr(ctx, ok ? 'Entry Approved' : 'Pass not valid'), textAlign: TextAlign.center,
          style: TextStyle(color: ok ? Colors.green.shade700 : Colors.red.shade700, fontWeight: FontWeight.bold)),
      content: ok
          ? Column(mainAxisSize: MainAxisSize.min, children: [
              Text('${r['visitorName'] ?? tr(ctx, 'Visitor')}', textAlign: TextAlign.center, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 6),
              Text('${tr(ctx, 'Flat')} ${r['flatNumber'] ?? ''}', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
              if ((r['purpose'] ?? '').toString().isNotEmpty)
                Text('${tr(ctx, 'Purpose')}: ${tr(ctx, _capitalize('${r['purpose']}'))}'),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                decoration: BoxDecoration(color: Colors.green.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
                child: Text(tr(ctx, 'APPROVED'), style: TextStyle(color: Colors.green.shade800, fontWeight: FontWeight.bold, letterSpacing: 1)),
              ),
            ])
          : Text(error ?? '', textAlign: TextAlign.center),
      actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'Done')))],
    ));
  }

  static String _capitalize(String v) => v.isEmpty ? v : v[0].toUpperCase() + v.substring(1);

  Future<void> markExit(String id, {bool sentAway = false}) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/exit'), success: tr(context, sentAway ? 'Recorded as sent back' : 'Exit recorded'));
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => jsonItems(await Api.instance.get('/visitors/today')),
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
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                flex: 3,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 56), padding: const EdgeInsets.symmetric(horizontal: 10)),
                  onPressed: scanPass,
                  icon: const Icon(Icons.qr_code_scanner, size: 26),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(context, 'Scan Guest QR'), maxLines: 1, softWrap: false)),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size(0, 56), padding: const EdgeInsets.symmetric(horizontal: 8)),
                  onPressed: enterPassCode,
                  icon: const Icon(Icons.pin_outlined),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(context, 'Enter Code'), maxLines: 1, softWrap: false)),
                ),
              ),
            ]),
          ]),
        ),
        itemBuilder: (context, v, refresh) {
          final status = '${v['approvalStatus'] ?? 'pending'}';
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
                v['hasPhoto'] == true && v['visitorId'] is String ? VisitorPhoto(visitorId: v['visitorId'] as String, size: 64) : const CircleAvatar(radius: 32, child: Icon(Icons.person)),
                const SizedBox(width: 12),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${v['visitorName']} → ${v['unitNumber'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  Text('${tr(context, visitorTypeLabels[v['visitorType']] ?? '')} · ${v['purpose'] ?? ''}'),
                  const SizedBox(height: 4),
                  Text(label, style: TextStyle(color: status == 'approved' ? statusOkInk : status == 'rejected' ? statusBadInk : statusWaitInk, fontWeight: FontWeight.w600)),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: v['visitorId'] is! String ? null : () => markExit(v['visitorId'] as String, sentAway: status == 'rejected'),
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

/// Reads the 6-digit code from a DigiNest pass QR ({"type":"DIGINEST_VISITOR_PASS","passCode":"123456"})
/// or from a QR that holds just the code. Returns null for anything else.
String? passCodeFromQr(String raw) {
  final text = raw.trim();
  if (RegExp(r'^\d{6}$').hasMatch(text)) return text;
  try {
    final decoded = jsonDecode(text);
    if (decoded is Map) {
      final code = '${decoded['passCode'] ?? ''}'.trim();
      if (RegExp(r'^\d{6}$').hasMatch(code)) return code;
    }
  } catch (_) {}
  return null;
}

/// Debounces the camera: the first non-empty QR text is accepted, every later callback is ignored
/// (the scanner can report the same code many times a second).
class ScanOnce {
  bool _done = false;
  bool get done => _done;

  String? accept(Iterable<String?> values) {
    if (_done) return null;
    for (final value in values) {
      if (value != null && value.trim().isNotEmpty) {
        _done = true;
        return value;
      }
    }
    return null;
  }
}

/// Full-screen camera scanner. Returns the first QR text it reads (only once).
class GuestQrScanPage extends StatefulWidget {
  const GuestQrScanPage({super.key});
  @override
  State<GuestQrScanPage> createState() => _GuestQrScanPageState();
}

class _GuestQrScanPageState extends State<GuestQrScanPage> {
  final controller = MobileScannerController(detectionSpeed: DetectionSpeed.noDuplicates, formats: const [BarcodeFormat.qrCode]);
  final _once = ScanOnce();

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    final value = _once.accept(capture.barcodes.map((b) => b.rawValue));
    if (value != null && mounted) Navigator.pop(context, value);
  }

  @override
  Widget build(BuildContext context) {
    final box = (MediaQuery.sizeOf(context).width * 0.7).clamp(200.0, 320.0);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(tr(context, 'Scan Guest QR')),
        actions: [
          IconButton(tooltip: tr(context, 'Torch'), icon: const Icon(Icons.flashlight_on_outlined), onPressed: () => controller.toggleTorch()),
        ],
      ),
      body: Stack(fit: StackFit.expand, children: [
        MobileScanner(
          controller: controller,
          onDetect: _onDetect,
          errorBuilder: (context, error, child) => Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(tr(context, 'Camera not available. Allow camera permission or enter the code instead.'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16)),
            ),
          ),
        ),
        IgnorePointer(
          child: Center(
            child: Container(
              width: box,
              height: box,
              decoration: BoxDecoration(border: Border.all(color: const Color(0xFFD4AF6A), width: 4), borderRadius: BorderRadius.circular(20)),
            ),
          ),
        ),
        Positioned(
          left: 24, right: 24, bottom: 32 + MediaQuery.viewPaddingOf(context).bottom,
          child: Text(tr(context, 'Point the camera at the guest’s QR code'),
              textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w600)),
        ),
      ]),
    );
  }
}

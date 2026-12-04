import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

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

  Future<void> _loadUnits() async {
    try {
      final data = await Api.instance.get('/society/units?pageSize=100') as Map;
      setState(() => units = [for (final u in data['items'] as List) Map<String, dynamic>.from(u as Map)].where((u) => u['status'] == 'active').toList());
    } catch (e) {
      if (mounted) showMessage(context, 'ફ્લેટની યાદી ન મળી: $e');
    }
  }

  Future<void> newVisitor() async {
    final name = TextEditingController();
    final phone = TextEditingController(text: '+91');
    final purpose = TextEditingController();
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
          final number = phone.text.replaceAll(' ', '');
          if (name.text.trim().isEmpty) return showMessage(ctx, 'નામ લખો');
          if (!RegExp(r'^\+[1-9]\d{9,14}$').hasMatch(number)) return showMessage(ctx, 'મોબાઇલ નંબર +91 સાથે 10 અંકનો લખો');
          if (purpose.text.trim().isEmpty) return showMessage(ctx, 'શું કામ છે તે લખો');
          if (unitId == null) return showMessage(ctx, 'ફ્લેટ / મકાન નંબર પસંદ કરો');
          if (photo == null) return showMessage(ctx, 'ફોટો પાડો');
          setSheet(() => sending = true);
          final ok = await attempt(ctx, () => Api.instance.postWithPhoto('/society/visitors', {
            'visitorName': name.text.trim(), 'phone': number, 'purpose': purpose.text.trim(),
            'unitId': unitId!, 'visitorType': type,
          }, photo!));
          if (ok && ctx.mounted) {
            Navigator.pop(ctx, true);
          } else {
            setSheet(() => sending = false);
          }
        }

        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
          child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const Text('ગેટ પર નવી એન્ટ્રી', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            GestureDetector(
              onTap: takePhoto,
              child: Container(
                height: 160,
                decoration: BoxDecoration(color: Colors.grey.shade100, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.grey.shade300)),
                child: photo == null
                    ? const Column(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.photo_camera, size: 48), Text('ફોટો પાડવા અહીં દબાવો')])
                    : ClipRRect(borderRadius: BorderRadius.circular(12), child: Image.memory(photo!, fit: BoxFit.cover, width: double.infinity)),
              ),
            ),
            TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'નામ *')),
            TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'મોબાઇલ નંબર *')),
            DropdownButtonFormField<String>(
              initialValue: type, decoration: const InputDecoration(labelText: 'કોણ છે'),
              items: [for (final e in visitorTypeLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setSheet(() => type = v ?? 'guest'),
            ),
            TextField(controller: purpose, decoration: const InputDecoration(labelText: 'કામ * (જેમ કે પ્લમ્બર, Amazon પાર્સલ, મળવા)')),
            DropdownButtonFormField<String>(
              initialValue: unitId, isExpanded: true, decoration: const InputDecoration(labelText: 'ફ્લેટ / મકાન નંબર *'),
              items: [for (final u in units) DropdownMenuItem(value: u['unitId'] as String, child: Text(u['unitNumber'] as String))],
              onChanged: (v) => setSheet(() => unitId = v),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: sending ? null : send,
              icon: const Icon(Icons.send),
              label: Padding(padding: const EdgeInsets.all(12), child: Text(sending ? 'મોકલે છે…' : 'ફ્લેટ માલિકને મોકલો')),
            ),
          ])),
        );
      }),
    );
    if (saved == true && mounted) {
      showMessage(context, 'ફ્લેટ માલિકને મોકલ્યું. OK આવે પછી જ અંદર જવા દો.');
      _refresh();
    }
  }

  Future<void> checkPass() async {
    final code = await askText(context, 'ગેસ્ટ પાસ કોડ (6 અંક)', keyboard: TextInputType.number);
    if (code == null || code.isEmpty || !mounted) return;
    final name = await askText(context, 'મહેમાનનું નામ');
    if (name == null || name.isEmpty || !mounted) return;
    final ok = await attempt(context, () => Api.instance.post('/society/visitors/passes/redeem', {'code': code, 'visitorName': name}),
        success: '✅ પાસ સાચો છે. અંદર જવા દો.');
    if (ok) _refresh();
  }

  Future<void> markExit(String id, {bool sentAway = false}) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/exit'), success: sentAway ? 'પાછા મોકલ્યાની નોંધ થઈ' : 'બહાર ગયાની નોંધ થઈ');
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/visitors?inside=true&pageSize=100')) as Map)['items'] as List,
        empty: 'અત્યારે ગેટ પર કે અંદર કોઈ નથી.',
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: OutlinedButton.icon(onPressed: checkPass, icon: const Icon(Icons.pin), label: const Text('ગેસ્ટ પાસ કોડ ચકાસો')),
        ),
        itemBuilder: (context, v, refresh) {
          final status = v['approvalStatus'] as String;
          final (Color color, String label) = switch (status) {
            'approved' => (Colors.green, '✅ OK મળ્યું, અંદર જવા દો'),
            'rejected' => (Colors.red, '❌ ના પાડી, અંદર ન જવા દો'),
            _ => (Colors.orange, '⏳ ફ્લેટ માલિકના જવાબની રાહ'),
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
                      child: Text(status == 'rejected' ? 'પાછા મોકલ્યા' : 'બહાર ગયા'),
                    ),
                  ),
                ])),
              ]),
            ),
          );
        },
      ),
      Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(onPressed: newVisitor, icon: const Icon(Icons.person_add), label: const Text('નવી એન્ટ્રી'))),
    ]);
  }
}

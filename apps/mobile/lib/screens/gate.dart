import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

/// Guard: record walk-in visitors, check guest pass codes, mark exits.
class GateScreen extends StatefulWidget {
  const GateScreen({super.key});
  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  final listKey = GlobalKey<LoadingListState>();
  List<Map<String, dynamic>> units = [];

  @override
  void initState() {
    super.initState();
    _loadUnits();
  }

  Future<void> _loadUnits() async {
    try {
      final data = await Api.instance.get('/society/units?pageSize=100') as Map;
      setState(() => units = [for (final u in data['items'] as List) Map<String, dynamic>.from(u as Map)].where((u) => u['status'] == 'active').toList());
    } catch (_) {
      // Guards without flat-list permission can still redeem passes.
    }
  }

  Future<void> newVisitor() async {
    final name = TextEditingController();
    final phone = TextEditingController(text: '+91');
    final purpose = TextEditingController();
    String? unitId;
    String type = 'guest';
    final saved = await showModalBottomSheet<bool>(
      context: context, isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) => Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('નવો મહેમાન', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          TextField(controller: name, decoration: const InputDecoration(labelText: 'નામ')),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'મોબાઇલ (વૈકલ્પિક)')),
          DropdownButtonFormField<String>(
            value: unitId, decoration: const InputDecoration(labelText: 'કયા ફ્લેટમાં'),
            items: [for (final u in units) DropdownMenuItem(value: u['unitId'] as String, child: Text(u['unitNumber'] as String))],
            onChanged: (v) => setSheet(() => unitId = v),
          ),
          DropdownButtonFormField<String>(
            value: type, decoration: const InputDecoration(labelText: 'પ્રકાર'),
            items: const [
              DropdownMenuItem(value: 'guest', child: Text('મહેમાન')),
              DropdownMenuItem(value: 'delivery', child: Text('ડિલિવરી')),
              DropdownMenuItem(value: 'cab', child: Text('કેબ')),
              DropdownMenuItem(value: 'service', child: Text('સર્વિસ / કારીગર')),
              DropdownMenuItem(value: 'other', child: Text('અન્ય')),
            ],
            onChanged: (v) => setSheet(() => type = v ?? 'guest'),
          ),
          TextField(controller: purpose, decoration: const InputDecoration(labelText: 'કારણ (વૈકલ્પિક)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              if (name.text.trim().isEmpty || unitId == null) { showMessage(ctx, 'નામ અને ફ્લેટ જરૂરી છે'); return; }
              final ok = await attempt(ctx, () => Api.instance.post('/society/visitors', {
                'visitorName': name.text.trim(), 'unitId': unitId, 'visitorType': type,
                'phone': phone.text.trim().length > 3 ? phone.text.trim() : null,
                'purpose': purpose.text.trim().isEmpty ? null : purpose.text.trim(),
              }));
              if (ok && ctx.mounted) Navigator.pop(ctx, true);
            },
            child: const Padding(padding: EdgeInsets.all(12), child: Text('નોંધો અને ફ્લેટને પૂછો')),
          ),
        ]),
      )),
    );
    if (saved == true && mounted) {
      showMessage(context, 'ફ્લેટને સંદેશ ગયો. મંજૂરીની રાહ જુઓ.');
      listKey.currentState?.refresh();
    }
  }

  Future<void> checkPass() async {
    final code = await askText(context, 'ગેસ્ટ પાસ કોડ (6 અંક)', keyboard: TextInputType.number);
    if (code == null || code.isEmpty || !mounted) return;
    final name = await askText(context, 'મહેમાનનું નામ');
    if (name == null || name.isEmpty || !mounted) return;
    final ok = await attempt(context, () => Api.instance.post('/society/visitors/passes/redeem', {'code': code, 'visitorName': name}),
        success: '✅ પાસ સાચો છે. અંદર જવા દો.');
    if (ok) listKey.currentState?.refresh();
  }

  Future<void> markExit(String id) async {
    await attempt(context, () => Api.instance.patch('/society/visitors/$id/exit'), success: 'બહાર ગયાની નોંધ થઈ');
    listKey.currentState?.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      LoadingList(
        key: listKey,
        load: () async => ((await Api.instance.get('/society/visitors?inside=true&pageSize=100')) as Map)['items'] as List,
        empty: 'અત્યારે કોઈ મહેમાન અંદર નથી.',
        header: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Row(children: [
            Expanded(child: OutlinedButton.icon(onPressed: checkPass, icon: const Icon(Icons.pin), label: const Text('પાસ કોડ ચકાસો'))),
          ]),
        ),
        itemBuilder: (context, v, refresh) => Card(
          margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
          child: ListTile(
            title: Text('${v['visitorName']} → ${v['unitNumber'] ?? ''}'),
            subtitle: Row(children: [StatusChip(v['approvalStatus'] as String), const SizedBox(width: 8), Text(shortDateTime(v['entryAt'] as String?))]),
            trailing: TextButton(onPressed: () => markExit(v['visitorId'] as String), child: const Text('બહાર ગયા')),
          ),
        ),
      ),
      Positioned(right: 16, bottom: 16, child: FloatingActionButton.extended(onPressed: newVisitor, icon: const Icon(Icons.person_add), label: const Text('નવો મહેમાન'))),
    ]);
  }
}

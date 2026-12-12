import 'package:flutter/material.dart';
import '../api.dart';
import '../widgets.dart';
import 'office/office_widgets.dart';
import '../localization.dart';
import '../unit_label_picker.dart';

class SocietySubscriptionScreen extends StatefulWidget {
  const SocietySubscriptionScreen({super.key});
  @override
  State<SocietySubscriptionScreen> createState() => _SocietySubscriptionScreenState();
}

class _SocietySubscriptionScreenState extends State<SocietySubscriptionScreen> {
  Map<String, dynamic>? data;
  String? error;
  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    try {
      final result = jsonMap(await Api.instance.get('/society/subscription'));
      if (mounted) setState(() { data = Map<String, dynamic>.from(result); error = null; });
    } catch (e) { if (mounted) setState(() => error = friendlyError(e)); }
  }
  String get supportMessage => 'Hello DigiNest Support, please help activate or renew our DigiNest Annual Plan. Plan: ₹3,000/year.';
  @override
  Widget build(BuildContext context) {
    final d = data;
    if (error != null && d == null) return ListView(children: [ErrorRetry(message: error!, onRetry: load)]);
    if (d == null) return const Center(child: CircularProgressIndicator());
    final raw = (d['status'] ?? d['subscriptionStatus'] ?? 'ACTIVE').toString().toUpperCase();
    final status = raw == 'ACTIVE' ? 'ACTIVE' : raw == 'EXPIRED' ? 'EXPIRED' : raw == 'PAUSED' ? 'PAUSED' : 'PENDING ACTIVATION';
    final planName = tr(context, (d['planName'] ?? 'DigiNest Annual Plan').toString());
    final annualFee = int.tryParse(d['annualFee']?.toString() ?? '') ?? 3000;
    final end = d['validUntil'];
    final expiry = end == null ? null : DateTime.tryParse(end.toString())?.toLocal().toString().split(' ').first;
    return ListView(padding: EdgeInsets.fromLTRB(16, 16, 16, 32 + MediaQuery.viewPaddingOf(context).bottom), children: [
      Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(planName, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        Text(Localizations.localeOf(context).languageCode == 'gu' ? '${localDigits(context, rupees(annualFee * 100))} ${tr(context, '/ year (Launch Offer)')}' : '₹$annualFee / year (Launch Offer)', style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 18),
        Text(tr(context, 'Current Status'), style: const TextStyle(color: Colors.black54)),
        const SizedBox(height: 4),
        Align(alignment: Alignment.centerLeft, child: Chip(label: Text(tr(context, status)), backgroundColor: status == 'ACTIVE' ? Colors.green.shade100 : null)),
        if (expiry != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${tr(context, 'Valid until:')} $expiry')),
        if (status == 'PENDING ACTIVATION') Padding(padding: const EdgeInsets.only(top: 6), child: Text(tr(context, 'Your society will become active after DigiNest support activates the annual plan.'))),
      ]))),
      const SizedBox(height: 12),
      Text(tr(context, 'Activation / Renewal'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
      const SizedBox(height: 4),
      Text(tr(context, 'For manual B2B activation or renewal, contact DigiNest support. No in-app payment gateway or Play Billing is used.')),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: () => shareToWhatsApp(context, supportMessage), icon: const Icon(Icons.chat), label: Text(tr(context, 'Contact Support / Renew on WhatsApp'))),
      TextButton.icon(onPressed: load, icon: const Icon(Icons.refresh), label: Text(tr(context, 'Refresh status'))),
    ]);
  }
}

class SocietyProfileScreen extends StatefulWidget {
  const SocietyProfileScreen({super.key});
  @override
  State<SocietyProfileScreen> createState() => _SocietyProfileScreenState();
}

class _SocietyProfileScreenState extends State<SocietyProfileScreen> {
  final name = TextEditingController();
  UnitLabel unitLabel = societyUnitLabel.value;
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    Api.instance.get('/society/me').then((result) {
      if (!mounted) return;
      final data = jsonMap(result);
      setState(() {
        name.text = jsonText(data['societyName']) ?? '';
        unitLabel = UnitLabel.fromJson(data);
        loading = false;
      });
    }).catchError((e) { if (mounted) { setState(() => loading = false); showMessage(context, friendlyError(e)); } });
  }

  @override
  void dispose() { name.dispose(); super.dispose(); }

  Future<void> save() async {
    if (name.text.trim().isEmpty) { showMessage(context, tr(context, 'Enter society name')); return; }
    setState(() => saving = true);
    try {
      final result = jsonMap(await Api.instance.patch('/societies/current', {'name': name.text.trim(), ...unitLabel.toJson()}));
      // Every screen switches to the new word straight away (e.g. "બંગલો અને સભ્યો").
      societyUnitLabel.value = result.containsKey('unitType') ? UnitLabel.fromJson(result) : unitLabel;
      if (mounted) showMessage(context, tr(context, 'Society profile updated.'));
    } catch (e) { if (mounted) showMessage(context, friendlyError(e)); }
    finally { if (mounted) setState(() => saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    // Room for the Android navigation bar (gesture or 3-button) so "ફેરફાર સાચવો" is never hidden.
    final bottom = MediaQuery.viewPaddingOf(context).bottom;
    return ListView(
      padding: EdgeInsets.fromLTRB(16, 16, 16, 32 + bottom),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      children: [
      Text(tr(context, 'Update the society name and the unit type shown across DigiNest.')),
      const SizedBox(height: 12),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr(context, 'Society Name'), border: const OutlineInputBorder())),
      const SizedBox(height: 20),
      UnitLabelPicker(initial: unitLabel, onChanged: (v) => unitLabel = v),
      const SizedBox(height: 16),
      FilledButton(onPressed: saving ? null : save, child: Text(tr(context, saving ? 'Saving…' : 'Save Changes'))),
    ]);
  }
}

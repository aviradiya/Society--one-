import 'package:flutter/material.dart';
import '../api.dart';
import '../widgets.dart';

class SocietySubscriptionScreen extends StatefulWidget {
  const SocietySubscriptionScreen({super.key});
  @override
  State<SocietySubscriptionScreen> createState() => _SocietySubscriptionScreenState();
}

class _SocietySubscriptionScreenState extends State<SocietySubscriptionScreen> {
  Map<String, dynamic>? data;
  bool busy = false;
  String? error;

  @override
  void initState() { super.initState(); load(); }

  Future<void> load() async {
    try {
      final result = await Api.instance.get('/society/subscription') as Map;
      if (mounted) setState(() { data = Map<String, dynamic>.from(result); error = null; });
    } catch (e) { if (mounted) setState(() => error = e.toString()); }
  }

  Future<void> requestRenewal() async {
    setState(() => busy = true);
    try {
      await Api.instance.post('/society/subscription/renewal-request', {'message': 'Please contact us with renewal and payment details.'});
      if (mounted) showMessage(context, 'Renewal request sent to DigiNest platform admin.');
    } catch (e) { if (mounted) showMessage(context, e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }

  @override
  Widget build(BuildContext context) {
    final d = data;
    if (error != null && d == null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(error!)));
    if (d == null) return const Center(child: CircularProgressIndicator());
    final status = (d['subscriptionStatus'] ?? 'TRIAL').toString().toUpperCase();
    final days = (d['remainingDays'] as num?)?.toInt() ?? 0;
    final end = d['validUntil'] ?? d['trialEndsAt'];
    return ListView(padding: const EdgeInsets.all(16), children: [
      Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Current subscription', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
        const SizedBox(height: 12),
        Row(children: [Expanded(child: Text(status, style: Theme.of(context).textTheme.headlineSmall)), Chip(label: Text('$days days left'))]),
        Text(status == 'TRIAL' ? '30-day free trial' : 'Society subscription validity'),
        if (end != null) Text('Valid until: ${DateTime.tryParse(end.toString())?.toLocal().toString().split(' ').first ?? end}'),
      ]))),
      const SizedBox(height: 12),
      const Text('Need more time or want to renew? Send a request to the DigiNest platform administrator. They can share the renewal and payment details with your society.'),
      const SizedBox(height: 12),
      FilledButton.icon(onPressed: busy ? null : requestRenewal, icon: const Icon(Icons.support_agent), label: Text(busy ? 'Sending…' : 'Contact / Request Renewal')),
      TextButton(onPressed: load, child: const Text('Refresh status')),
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
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    Api.instance.get('/society/me').then((result) {
      if (mounted) setState(() { name.text = (result as Map)['societyName']?.toString() ?? ''; loading = false; });
    }).catchError((e) { if (mounted) { setState(() => loading = false); showMessage(context, e.toString()); } });
  }

  @override
  void dispose() { name.dispose(); super.dispose(); }

  Future<void> save() async {
    if (name.text.trim().isEmpty) { showMessage(context, 'Enter society name'); return; }
    setState(() => saving = true);
    try {
      await Api.instance.patch('/societies/current', {'name': name.text.trim()});
      if (mounted) showMessage(context, 'Society profile updated.');
    } catch (e) { if (mounted) showMessage(context, e.toString()); }
    finally { if (mounted) setState(() => saving = false); }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) return const Center(child: CircularProgressIndicator());
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Update the society display name shown across DigiNest.'),
      const SizedBox(height: 12),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Society Name', border: OutlineInputBorder())),
      const SizedBox(height: 16),
      FilledButton(onPressed: saving ? null : save, child: Text(saving ? 'Saving…' : 'Save Changes')),
    ]);
  }
}

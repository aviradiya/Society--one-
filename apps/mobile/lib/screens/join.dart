import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';

/// First-time setup: redeem the invitation code from the society office,
/// or (for existing members on a new phone) enter the Society ID.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, required this.onJoined, required this.onLogout});
  final VoidCallback onJoined;
  final VoidCallback onLogout;
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final code = TextEditingController();
  final societyId = TextEditingController();
  bool busy = false;

  Future<void> redeem() async {
    setState(() => busy = true);
    final ok = await attempt(context, () async {
      final result = await Api.instance.post('/society/invitations/redeem', {'secret': code.text.trim()}) as Map;
      await Api.instance.saveSociety(result['societyId'] as String);
    }, success: 'સોસાયટીમાં જોડાઈ ગયા');
    if (mounted) setState(() => busy = false);
    if (ok) widget.onJoined();
  }

  Future<void> useExisting() async {
    final id = societyId.text.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      showMessage(context, 'Society ID સાચો લખો');
      return;
    }
    await Api.instance.saveSociety(id);
    widget.onJoined();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('સોસાયટીમાં જોડાઓ'), actions: [TextButton(onPressed: widget.onLogout, child: const Text('Logout'))]),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const Text('સોસાયટી ઓફિસે આપેલો આમંત્રણ કોડ અહીં લખો:'),
        const SizedBox(height: 12),
        TextField(controller: code, maxLines: 2, decoration: const InputDecoration(labelText: 'આમંત્રણ કોડ', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy ? null : redeem, child: const Padding(padding: EdgeInsets.all(12), child: Text('જોડાઓ'))),
        const Divider(height: 48),
        const Text('પહેલેથી સભ્ય છો અને નવો ફોન છે? Society ID લખો:'),
        const SizedBox(height: 12),
        TextField(controller: societyId, decoration: const InputDecoration(labelText: 'Society ID', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: busy ? null : useExisting, child: const Padding(padding: EdgeInsets.all(12), child: Text('ખોલો'))),
      ]),
    );
  }
}

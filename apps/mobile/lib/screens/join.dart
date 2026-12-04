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
    }, success: 'You have joined the society');
    if (mounted) setState(() => busy = false);
    if (ok) widget.onJoined();
  }

  Future<void> useExisting() async {
    final id = societyId.text.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      showMessage(context, 'Enter a valid Society ID');
      return;
    }
    await Api.instance.saveSociety(id);
    widget.onJoined();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Join your society'), actions: [TextButton(onPressed: widget.onLogout, child: const Text('Logout'))]),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        const Text('Enter the invitation code from your society office:'),
        const SizedBox(height: 12),
        TextField(controller: code, maxLines: 2, decoration: const InputDecoration(labelText: 'Invitation code', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy ? null : redeem, child: const Padding(padding: EdgeInsets.all(12), child: Text('Join'))),
        const Divider(height: 48),
        const Text('Already a member on a new phone? Enter the Society ID:'),
        const SizedBox(height: 12),
        TextField(controller: societyId, decoration: const InputDecoration(labelText: 'Society ID', border: OutlineInputBorder())),
        const SizedBox(height: 12),
        OutlinedButton(onPressed: busy ? null : useExisting, child: const Padding(padding: EdgeInsets.all(12), child: Text('Open'))),
      ]),
    );
  }
}

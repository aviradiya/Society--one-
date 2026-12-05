import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import '../theme.dart';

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
      body: ListView(padding: EdgeInsets.zero, children: [
        BrandHeader(
          title: 'Join your society',
          subtitle: 'Use the code your society office sent you',
          trailing: TextButton.icon(
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text('Logout', style: TextStyle(color: Colors.white)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 24, 20, 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Row(children: [
                  Icon(Icons.mark_email_read_outlined, color: brandBlue),
                  SizedBox(width: 8),
                  Expanded(child: Text('I have an invitation code', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                ]),
                const SizedBox(height: 14),
                TextField(controller: code, maxLines: 2, decoration: const InputDecoration(labelText: 'Invitation code', hintText: 'Paste the code here')),
                const SizedBox(height: 14),
                FilledButton(onPressed: busy ? null : redeem, child: Text(busy ? 'Please wait…' : 'Join')),
              ]),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Row(children: [
                  Icon(Icons.phonelink_setup, color: brandTeal),
                  SizedBox(width: 8),
                  Expanded(child: Text('Already a member? New phone?', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                ]),
                const SizedBox(height: 6),
                const Text('Enter your Society ID to open it again.', style: TextStyle(color: Colors.black54)),
                const SizedBox(height: 14),
                TextField(controller: societyId, decoration: const InputDecoration(labelText: 'Society ID')),
                const SizedBox(height: 14),
                OutlinedButton(onPressed: busy ? null : useExisting, child: const Text('Open')),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

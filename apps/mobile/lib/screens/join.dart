import 'package:flutter/material.dart';

import '../api.dart';
import '../widgets.dart';
import '../theme.dart';

/// After login with no society chosen: open the person's society automatically
/// (new phone, reinstall, newly added Society Admin). Otherwise redeem the
/// invitation code from the society office, or enter the Society ID.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, required this.onJoined, required this.onLogout});
  final VoidCallback onJoined;
  final VoidCallback onLogout;
  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  // Open automatically only once per app start, so a society that then refuses access
  // (e.g. paused) shows the choices instead of trying again and again.
  static bool _autoOpened = false;

  final code = TextEditingController();
  final societyId = TextEditingController();
  bool busy = false;
  bool finding = true;
  List<Map<String, dynamic>> mine = [];

  @override
  void initState() {
    super.initState();
    findMySocieties();
  }

  /// Societies this phone number already belongs to. One → open it straight away.
  Future<void> findMySocieties() async {
    try {
      final result = await Api.instance.get('/me/societies') as Map;
      final items = (result['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (items.length == 1 && !_autoOpened) {
        _autoOpened = true;
        await open(items.first['societyId'] as String);
        return;
      }
      if (mounted) setState(() => mine = items);
    } catch (_) {
      // Older server or no connection: the manual options below still work.
    }
    if (mounted) setState(() => finding = false);
  }

  Future<void> open(String id) async {
    await Api.instance.saveSociety(id);
    widget.onJoined();
  }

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
    await open(id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: finding
          ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              CircularProgressIndicator(),
              SizedBox(height: 16),
              Text('Finding your society…'),
            ]))
          : ListView(padding: EdgeInsets.zero, children: [
        BrandHeader(
          title: 'Join your society',
          subtitle: 'Use the code your society office sent you',
          trailing: TextButton.icon(
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout, color: Colors.white),
            label: const Text('Logout', style: TextStyle(color: Colors.white)),
          ),
        ),
        if (mine.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Your societies', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text('This phone number is a member of these. Tap one to open it.', style: TextStyle(color: Colors.black54)),
                  const SizedBox(height: 8),
                  for (final s in mine)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.apartment, color: brandBlue),
                      title: Text(s['societyName'] as String? ?? 'Society'),
                      subtitle: s['city'] == null ? null : Text(s['city'] as String),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => open(s['societyId'] as String),
                    ),
                ]),
              ),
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

import 'package:flutter/material.dart';
import '../localization.dart';
import '../unit_label_picker.dart';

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

  /// Tests start each run as a fresh app start.
  @visibleForTesting
  static void resetAutoOpen() => _JoinScreenState._autoOpened = false;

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

  @override
  void dispose() {
    code.dispose();
    societyId.dispose();
    super.dispose();
  }

  /// Societies this phone number already belongs to. One → open it straight away.
  Future<void> findMySocieties() async {
    try {
      final result = jsonMap(await Api.instance.get('/me/societies'));
      final items = (result['items'] as List).map((e) => Map<String, dynamic>.from(e as Map)).toList();
      if (items.length == 1 && !_autoOpened) {
        _autoOpened = true;
        await open(items.first['societyId'] as String);
        return;
      }
      if (items.isEmpty && await _autoJoinGuard()) return;
      if (mounted) setState(() => mine = items);
    } catch (_) {
      // Older server or no connection: the manual options below still work.
    }
    if (mounted) setState(() => finding = false);
  }

  /// Security Guard first login: if the office invited this (OTP-verified) number as a guard,
  /// join that society straight away — no invitation code to paste. Returns true if joined.
  Future<bool> _autoJoinGuard() async {
    try {
      final result = jsonMap(await Api.instance.post('/society/invitations/auto-join-guard', {}));
      if (result['joined'] == true && result['societyId'] is String) {
        if (mounted) showMessage(context, tr(context, 'You have joined the society'));
        await open(result['societyId'] as String);
        return true;
      }
    } catch (_) {
      // No pending guard invitation, or an older server: show the invitation-code screen.
    }
    return false;
  }

  Future<void> open(String id) async {
    await Api.instance.saveSociety(id);
    widget.onJoined();
  }

  Future<void> registerSociety() async {
    final society = TextEditingController();
    final address = TextEditingController();
    final flat = TextEditingController(text: 'A-101');
    final president = TextEditingController();
    final formKey = GlobalKey<FormState>();
    // What this society calls its homes; chosen here, changeable later in Society Profile.
    var unitLabel = UnitLabel.presetOf('FLAT')!;
    final values = await showModalBottomSheet<Map<String, String>>(
      context: context, isScrollControlled: true, showDragHandle: true,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) => SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, MediaQuery.viewInsetsOf(ctx).bottom + 20),
          child: Form(key: formKey, child: ListView(shrinkWrap: true, children: [
            Text(tr(ctx, 'Register New Society'), style: Theme.of(ctx).textTheme.titleLarge),
            const SizedBox(height: 16),
            TextFormField(controller: society, decoration: InputDecoration(labelText: tr(ctx, 'Society Name')), validator: (v) => v == null || v.trim().isEmpty ? tr(ctx, 'Enter society name') : null),
            const SizedBox(height: 12),
            TextFormField(controller: address, decoration: InputDecoration(labelText: tr(ctx, 'City / Address')), validator: (v) => v == null || v.trim().isEmpty ? tr(ctx, 'Enter city or address') : null),
            const SizedBox(height: 16),
            UnitLabelPicker(initial: unitLabel, onChanged: (v) => setSheet(() => unitLabel = v)),
            const SizedBox(height: 16),
            TextFormField(controller: flat, decoration: InputDecoration(labelText: trWithUnit(ctx, "President's Flat Number", unitLabel)), validator: (v) => v == null || v.trim().isEmpty ? trWithUnit(ctx, 'Enter the flat number', unitLabel) : null),
            const SizedBox(height: 12),
            TextFormField(controller: president, decoration: InputDecoration(labelText: tr(ctx, "President's Name")), validator: (v) => v == null || v.trim().isEmpty ? tr(ctx, 'Enter president name') : null),
            const SizedBox(height: 18),
            FilledButton(onPressed: () {
              if (formKey.currentState!.validate()) {
                Navigator.pop(ctx, {
                  'societyName': society.text.trim(), 'cityAddress': address.text.trim(),
                  'flatNumber': flat.text.trim(), 'presidentName': president.text.trim(),
                  'unitType': unitLabel.type, 'unitLabelGu': unitLabel.gu, 'unitLabelEn': unitLabel.en,
                });
              }
            }, child: Text(tr(ctx, 'Create Society & Continue'))),
          ])),
        ),
      )),
    );
    society.dispose(); address.dispose(); flat.dispose(); president.dispose();
    if (values == null || !mounted) return;
    setState(() => busy = true);
    final ok = await attempt(context, () async {
      final result = jsonMap(await Api.instance.post('/societies/register', values));
      await Api.instance.saveSociety(result['societyId'] as String);
    }, success: 'Society registered. Opening Office…');
    if (mounted) setState(() => busy = false);
    if (ok) widget.onJoined();
  }

  Future<void> redeem() async {
    setState(() => busy = true);
    final ok = await attempt(context, () async {
      final result = jsonMap(await Api.instance.post('/society/invitations/redeem', {'secret': code.text.trim()}));
      await Api.instance.saveSociety(result['societyId'] as String);
    }, success: tr(context, 'You have joined the society'));
    if (mounted) setState(() => busy = false);
    if (ok) widget.onJoined();
  }

  Future<void> useExisting() async {
    final id = societyId.text.trim();
    if (!RegExp(r'^[0-9a-fA-F-]{36}$').hasMatch(id)) {
      showMessage(context, tr(context, 'Enter a valid Society ID'));
      return;
    }
    await open(id);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: finding
          ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [
              const CircularProgressIndicator(),
              const SizedBox(height: 16),
              Text(tr(context, 'Finding your society…')),
            ]))
          : ListView(padding: EdgeInsets.zero, children: [
        BrandHeader(
          title: tr(context, 'Join your society'),
          subtitle: tr(context, 'Use the code your society office sent you'),
          trailing: TextButton.icon(
            onPressed: widget.onLogout,
            icon: const Icon(Icons.logout, color: Colors.white),
            label: Text(tr(context, 'Logout'), style: const TextStyle(color: Colors.white)),
          ),
        ),
        if (mine.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 24, 20, 0),
            child: Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(tr(context, 'Your societies'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  Text(tr(context, 'This phone number is a member of these. Tap one to open it.'), style: const TextStyle(color: Colors.black54)),
                  const SizedBox(height: 8),
                  for (final s in mine)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.apartment, color: brandBlue),
                      title: Text(jsonText(s['societyName']) ?? tr(context, 'Society')),
                      subtitle: s['city'] == null ? null : Text('${s['city'] ?? ''}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => open('${s['societyId']}'),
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
                Row(children: [
                  const Icon(Icons.mark_email_read_outlined, color: brandBlue),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr(context, 'I have an invitation code'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                ]),
                const SizedBox(height: 14),
                TextField(controller: code, maxLines: 2, decoration: InputDecoration(labelText: tr(context, 'Invitation code'), hintText: tr(context, 'Paste the code here'))),
                const SizedBox(height: 14),
                FilledButton(onPressed: busy ? null : redeem, child: Text(busy ? tr(context, 'Please wait…') : tr(context, 'Join'))),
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
                Row(children: [
                  const Icon(Icons.phonelink_setup, color: brandTeal),
                  const SizedBox(width: 8),
                  Expanded(child: Text(tr(context, 'Already a member? New phone?'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold))),
                ]),
                const SizedBox(height: 6),
                Text(tr(context, 'Enter your Society ID to open it again.'), style: const TextStyle(color: Colors.black54)),
                const SizedBox(height: 14),
                TextField(controller: societyId, decoration: InputDecoration(labelText: tr(context, 'Society ID'))),
                const SizedBox(height: 14),
                OutlinedButton(onPressed: busy ? null : useExisting, child: Text(tr(context, 'Open'))),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}

import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../push.dart';
import 'bills.dart';
import 'complaints.dart';
import 'gate.dart';
import 'resident_home.dart';
import 'about.dart';
import 'visitors.dart';
import 'office/members.dart';
import 'office/more.dart';
import 'office/office_bills.dart';
import 'office/office_home.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';
import '../theme.dart';
import '../localization.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.membership, required this.onLogout, required this.onSocietyChanged, this.onReturnToPlatform});
  final Membership membership;
  final VoidCallback onLogout;
  final Future<void> Function(String societyId) onSocietyChanged;
  final Future<void> Function()? onReturnToPlatform;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;
  /// Tab names as last built, so a tapped notification can open the right tab.
  List<String> labels = const [];
  final subs = <StreamSubscription<RemoteMessage>>[];

  final List<Map<String, String>> _pushUpdates = [];
  bool _updatesLoading = false;

  String get _updatesStorageKey {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'unknown-user';
    return 'diginest_society_updates_${widget.membership.societyId}_$uid';
  }

  bool get _hasNewUpdates => _pushUpdates.isNotEmpty;

  Future<void> _loadSavedUpdates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getString(_updatesStorageKey);
      if (saved != null) {
        final decoded = jsonDecode(saved);
        if (decoded is List) {
          _pushUpdates
            ..clear()
            ..addAll(decoded.whereType<Map>().map((item) => Map<String, String>.from(item)));
        }
      }
    } catch (_) {
      // A corrupt local cache must not prevent the home screen from opening.
    }
    if (mounted) setState(() {});
  }

  Future<void> _saveUpdates() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_updatesStorageKey, jsonEncode(_pushUpdates));
    } catch (_) {
      // Push notifications and the rest of the app continue if local storage is unavailable.
    }
  }

  void _rememberPushUpdate(RemoteMessage message) {
    final type = message.data['type'];
    if (type != 'notice' && type != 'complaint') return;
    final title = type == 'complaint'
        ? 'New complaint'
        : (message.notification?.title ?? 'New notice');
    final body = type == 'complaint'
        ? 'A new complaint has been submitted. Open DigiNest for updates.'
        : (message.notification?.body ?? 'A new society notice is available.');
    setState(() {
      _pushUpdates.insert(0, {'title': title, 'body': body, 'type': type});
      if (_pushUpdates.length > 10) _pushUpdates.removeLast();
    });
    unawaited(_saveUpdates());
  }

  // Platform Super Admins receive the global list; other users see only their memberships.
  Future<void> _chooseSociety() async {
    var isSuperAdmin = false;
    try {
      Map response;
      try {
        response = await Api.instance.get('/platform/societies') as Map;
        isSuperAdmin = true;
      } catch (_) {
        response = await Api.instance.get('/me/societies') as Map;
      }
      final societies = (response['items'] as List? ?? const []).whereType<Map>().map((item) => Map<String, dynamic>.from(item)).toList();
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context, showDragHandle: true, isScrollControlled: true,
        builder: (sheetContext) => SafeArea(child: ListView(
          shrinkWrap: true, padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Switch society', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
            if (isSuperAdmin && widget.onReturnToPlatform != null) ...[
              ListTile(
                leading: const Icon(Icons.admin_panel_settings_outlined),
                title: const Text('Super Admin Dashboard'),
                subtitle: const Text('Return to platform management'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () {
                  Navigator.pop(sheetContext);
                  widget.onReturnToPlatform!();
                },
              ),
              const Divider(),
            ],
            if (societies.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No societies are linked to this account yet.')),
            for (final society in societies)
              ListTile(
                leading: const Icon(Icons.apartment_outlined),
                title: Text(society['societyName']?.toString() ?? society['name']?.toString() ?? 'Society'),
                subtitle: Text([if ((society['city']?.toString() ?? '').isNotEmpty) society['city'].toString(), if ((society['role']?.toString() ?? '').isNotEmpty) society['role'].toString()].join(' · ')),
                trailing: society['societyId'] == widget.membership.societyId ? const Icon(Icons.check_circle, color: Colors.green) : const Icon(Icons.chevron_right),
                selected: society['societyId'] == widget.membership.societyId,
                onTap: society['societyId'] == widget.membership.societyId ? null : () {
                  final id = (society['societyId'] ?? society['id'])?.toString();
                  Navigator.pop(sheetContext);
                  if (id != null && id.isNotEmpty) widget.onSocietyChanged(id);
                },
              ),
            if (isSuperAdmin) ...[
              const Divider(height: 24),
              FilledButton.icon(icon: const Icon(Icons.add), label: const Text('+ Create New Society'), onPressed: () { Navigator.pop(sheetContext); _createSociety(); }),
            ],
          ],
        )),
      );
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not load your societies: $e'))); }
  }

  Future<void> _createSociety() async {
    final name = TextEditingController(), city = TextEditingController(), address = TextEditingController(), adminPhone = TextEditingController(), flat = TextEditingController();
    final payload = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create New Society'),
        content: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Society name')),
          TextField(controller: city, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'City')),
          TextField(controller: address, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Address')),
          TextField(controller: adminPhone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Initial Society Admin phone')),
          TextField(controller: flat, decoration: const InputDecoration(labelText: 'Admin flat number')),
        ])),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Cancel')),
          FilledButton(onPressed: () {
            if (name.text.trim().isEmpty || city.text.trim().isEmpty || adminPhone.text.trim().isEmpty || flat.text.trim().isEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Please complete all required fields.'))); return;
            }
            Navigator.pop(dialogContext, {'name': name.text.trim(), 'city': city.text.trim(), 'address': address.text.trim(), 'adminPhone': normalizePhone(adminPhone.text.trim()), 'flatNumber': flat.text.trim()});
          }, child: const Text('Create')),
        ],
      ),
    );
    name.dispose(); city.dispose(); address.dispose(); adminPhone.dispose(); flat.dispose();
    if (payload == null || !mounted) return;
    try {
      final result = await Api.instance.post('/platform/societies', {'companyName': payload['name'], 'societyName': payload['name'], 'city': payload['city'], 'address': payload['address'], 'adminPhone': payload['adminPhone'], 'flatNumber': payload['flatNumber']}) as Map;
      final societyId = result['societyId']?.toString();
      if (societyId == null || societyId.isEmpty) throw ApiException('Society was created but no Society ID was returned.');
      await widget.onSocietyChanged(societyId);
      if (!mounted) return;
      final secret = result['invitationSecret']?.toString() ?? '';
      await showDialog<void>(context: context, builder: (dialogContext) => AlertDialog(
        title: const Text('Society created'),
        content: SelectableText(secret.isEmpty
            ? 'Society created. The initial Society Admin (' + (payload['adminPhone'] ?? '') + ') already has an active DigiNest account and has been assigned to flat ' + (payload['flatNumber'] ?? '') + '.'
            : 'Share this one-time invitation code with the initial Society Admin (' + (payload['adminPhone'] ?? '') + '). It expires in 7 days.\\n\\n' + secret),
        actions: [
          if (secret.isNotEmpty)
            TextButton(onPressed: () async { await Clipboard.setData(ClipboardData(text: secret)); if (dialogContext.mounted) Navigator.pop(dialogContext); }, child: const Text('Copy code')),
          TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('Close')),
        ],
      ));
    } catch (e) { if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not create society: $e'))); }
  }
  Future<void> _openSocietyUpdates() async {
    if (_updatesLoading) return;
    setState(() => _updatesLoading = true);
    List<Map<String, dynamic>> notices = [];
    try {
      final response = await Api.instance.get('/society/notices?pageSize=8') as Map;
      notices = (response['items'] as List? ?? const [])
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    } catch (_) {
      // Push updates remain available even if the notices endpoint is offline.
    }
    if (!mounted) return;
    setState(() => _updatesLoading = false);
    final pushItems = List<Map<String, String>>.from(_pushUpdates);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheetContext) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(sheetContext).height * 0.65,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
            children: [
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Society Updates', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              ),
              if (pushItems.isNotEmpty) ...[
                const Text('New activity', style: TextStyle(fontWeight: FontWeight.w600)),
                for (final item in pushItems)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(item['type'] == 'complaint' ? Icons.build_outlined : Icons.campaign_outlined),
                    title: Text(item['title'] ?? 'Society update'),
                    subtitle: Text(item['body'] ?? ''),
                    onTap: () {
                      Navigator.pop(sheetContext);
                      final target = item['type'] == 'complaint' ? 'Complaints' : 'Notices';
                      final tab = labels.indexOf(target);
                      if (tab >= 0 && mounted) setState(() => index = tab);
                    },
                  ),
                const Divider(),
              ],
              const Text('Recent notices', style: TextStyle(fontWeight: FontWeight.w600)),
              if (notices.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('No published notices available.'),
                ),
              for (final notice in notices)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.campaign_outlined),
                  title: Text(notice['title']?.toString() ?? 'Notice'),
                  subtitle: Text(
                    notice['body']?.toString() ?? '',
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    final tab = labels.indexOf('Notices');
                    if (tab >= 0 && mounted) setState(() => index = tab);
                  },
                ),
            ],
          ),
        ),
      ),
    );
    if (mounted && pushItems.isNotEmpty) {
      setState(() {
        _pushUpdates.removeWhere((item) => pushItems.contains(item));
      });
      await _saveUpdates();
    }
  }


  @override
  void initState() {
    super.initState();
    unawaited(_loadSavedUpdates());
    try {
      subs.add(FirebaseMessaging.onMessage.listen((m) => _handle(m, foreground: true)));
      subs.add(FirebaseMessaging.onMessageOpenedApp.listen((m) => _handle(m, foreground: false)));
      FirebaseMessaging.instance.getInitialMessage().then((m) {
        if (m != null) _handle(m, foreground: false);
      });
    } catch (_) {
      // Push not available on this device; the app still works by refreshing.
    }
  }

  @override
  void dispose() {
    for (final s in subs) {
      s.cancel();
    }
    super.dispose();
  }

  /// Visitor at the gate → the flat owner sees the photo and OK / No buttons right away.
  void _handle(RemoteMessage m, {required bool foreground}) {
    if (!mounted) return;
    final type = m.data['type'];
    final id = m.data['id'];
    // Whatever it was about (bill, payment, complaint, notice), open lists reload.
    dataChanged.value++;
    _rememberPushUpdate(m);
    // Visitor at the gate (or the flat's answer for the guard): ring even though the app is open.
    if (foreground && type == 'visitor') Push.ring();
    if (widget.membership.isGuard) {
      gateRefresh.value++;
      if (foreground && m.notification != null) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${m.notification!.title ?? ''}: ${m.notification!.body ?? ''}')));
      }
      return;
    }
    if (type == 'visitor' && id is String) {
      // Residents jump to Visitors. Office members keep their tab (they have no Visitors tab).
      if (!widget.membership.isOffice) _goTo('Visitors');
      showVisitorApproval(context, id);
    } else if (!foreground) {
      // Opened from the notification: go to the page it is about.
      final target = switch (type) {
        'invoice' => 'Bills',
        'payment' => 'Office',
        'complaint' => 'Complaints',
        'notice' => 'Notices',
        _ => null,
      };
      var i = target == null ? -1 : labels.indexOf(target);
      // Residents have no Notices tab: their Home shows the latest notice.
      if (i < 0 && target != null) i = labels.indexOf('Home');
      if (i >= 0) setState(() => index = i);
    } else if (m.notification != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m.notification!.title ?? '')));
    }
  }

  void _goTo(String tab) {
    final i = labels.indexOf(tab);
    if (i >= 0) setState(() => index = i);
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.membership;
    final tabs = m.isGuard
        ? <(String, IconData, Widget)>[
            ('Visitor Entry', Icons.door_front_door_outlined, const GateScreen()),
          ]
        : m.isOffice
        // Society office (admin / committee): everything the web panel did, inside the app.
        ? <(String, IconData, Widget)>[
            ('Office', Icons.dashboard_outlined, OfficeHomeScreen(membership: m)),
            ('Bills', Icons.receipt_long_outlined, OfficeBillsScreen(membership: m)),
            if (m.role == 'society_admin') ('Members', Icons.groups_outlined, MembersScreen(membership: m)),
            ('Complaints', Icons.build_outlined, ComplaintsScreen(membership: m)),
            ('More', Icons.menu, OfficeMoreScreen(membership: m)),
          ]
        // Residents: Home first (bill, visitor at the gate, notice, voting); Notices and Voting live under More.
        : <(String, IconData, Widget)>[
            ('Home', Icons.home_outlined, ResidentHomeScreen(membership: m, goTo: _goTo)),
            ('Bills', Icons.receipt_long_outlined, BillsScreen(membership: m)),
            ('Visitors', Icons.people_outline, const VisitorsScreen()),
            ('Complaints', Icons.build_outlined, ComplaintsScreen(membership: m)),
            ('More', Icons.menu, ResidentMoreScreen(membership: m)),
          ];
    labels = [for (final t in tabs) t.$1];
    final current = index < tabs.length ? index : 0;
    return Scaffold(
      appBar: AppBar(
        flexibleSpace: Container(decoration: const BoxDecoration(gradient: brandGradient)),
        titleSpacing: 4,
        actionsPadding: EdgeInsets.zero,
        leading: const Padding(padding: EdgeInsets.all(8), child: AppLogo(size: 40)),
        title: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: _chooseSociety,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Flexible(child: Text(m.societyName, maxLines: 1, overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
              const SizedBox(width: 3),
              const Icon(Icons.arrow_drop_down, color: Colors.white, size: 20),
            ]),
            Text(m.isGuard ? tr(context, 'Guard') : (m.unitNumber != null ? 'Flat ${m.unitNumber}' : (m.isOffice ? tr(context, 'Society office') : tr(context, 'Member'))),
                style: const TextStyle(fontSize: 13)),
          ]),
        ),
        actions: [
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 40),
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            tooltip: 'Society Updates',
            onPressed: _updatesLoading ? null : _openSocietyUpdates,
            icon: _updatesLoading
                ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                : Badge(
                    isLabelVisible: _hasNewUpdates,
                    child: const Icon(Icons.notifications_outlined),
                  ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 0),
            child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: Colors.white,
              side: BorderSide(color: Colors.white.withValues(alpha: 0.75)),
              padding: const EdgeInsets.symmetric(horizontal: 4),
              minimumSize: const Size(0, 34),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              visualDensity: VisualDensity.compact,
              shape: const StadiumBorder(),
            ),
            onPressed: () async {
              await showDialog<void>(
                context: context,
                builder: (dialogContext) => AlertDialog(
                  title: Text(tr(dialogContext, 'Choose language')),
                  content: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (final locale in supportedAppLocales)
                        ListTile(
                          title: Text(appLanguageNames[locale.languageCode] ?? locale.languageCode),
                          trailing: appLocale.value.languageCode == locale.languageCode ? const Icon(Icons.check, color: Colors.green) : null,
                          onTap: () async {
                            await setAppLocale(locale);
                            if (dialogContext.mounted) Navigator.pop(dialogContext);
                          },
                        ),
                    ],
                  ),
                ),
              );
            },
            child: Text(appLocale.value.languageCode.toUpperCase(), maxLines: 1),
          ),
          ),
          IconButton(
            constraints: const BoxConstraints(minWidth: 32, minHeight: 40),
            padding: EdgeInsets.zero,
            visualDensity: VisualDensity.compact,
            tooltip: tr(context, 'Logout'),
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                title: Text(tr(ctx, 'Log out?')),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(ctx, 'No'))),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(ctx, 'Yes'))),
                ],
              ));
              if (ok == true) widget.onLogout();
            },
          ),
        ],
      ),
      body: IndexedStack(index: current, children: [for (final t in tabs) t.$3]),
      // Large phone font settings made tab labels wrap ("Complaint / s"), so cap scaling here only.
      bottomNavigationBar: SafeArea(
        top: false,
        child: NavigationBar(
          height: 72,
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          selectedIndex: current,
          onDestinationSelected: (i) => setState(() => index = i),
          destinations: [
            for (final t in tabs)
              NavigationDestination(
                icon: Icon(t.$2),
                selectedIcon: Icon(t.$2),
                label: tr(context, t.$1),
              ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';

import '../api.dart';
import '../push.dart';
import 'bills.dart';
import 'complaints.dart';
import 'gate.dart';
import 'resident_home.dart';
import 'visitors.dart';
import 'office/members.dart';
import 'office/more.dart';
import 'office/office_bills.dart';
import 'office/office_home.dart';
import '../visitor_widgets.dart';
import '../widgets.dart';
import '../theme.dart';
import '../localization.dart';

const _buildCommit = String.fromEnvironment('BUILD_COMMIT', defaultValue: 'unknown');
const _buildNumber = String.fromEnvironment('BUILD_NUMBER', defaultValue: 'local');
const _buildDate = String.fromEnvironment('BUILD_DATE', defaultValue: 'unknown');

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.membership, required this.onLogout});
  final Membership membership;
  final VoidCallback onLogout;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;
  /// Tab names as last built, so a tapped notification can open the right tab.
  List<String> labels = const [];
  final subs = <StreamSubscription<RemoteMessage>>[];

  @override
  void initState() {
    super.initState();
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
        titleSpacing: 12,
        leading: const Padding(padding: EdgeInsets.all(8), child: AppLogo(size: 40)),
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.societyName, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          Text(m.isGuard ? tr(context, 'Guard') : (m.unitNumber != null ? 'Flat ${m.unitNumber}' : (m.isOffice ? tr(context, 'Society office') : tr(context, 'Member'))),
              style: const TextStyle(fontSize: 13)),
        ]),
        actions: [
          TextButton(
            style: TextButton.styleFrom(foregroundColor: Colors.white),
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
            child: Text(tr(context, 'Language')),
          ),
          IconButton(
            tooltip: 'App build information',
            icon: const Icon(Icons.info_outline),
            onPressed: () => showAboutDialog(
              context: context,
              applicationName: 'DigiNest',
              applicationVersion: '0.1.0+$_buildNumber',
              children: [
                const SizedBox(height: 8),
                SelectableText('Commit: $_buildCommit'),
                Text('Built: $_buildDate'),
              ],
            ),
          ),
          IconButton(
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
          height: 80,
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

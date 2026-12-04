import 'package:flutter/material.dart';

import '../api.dart';
import 'bills.dart';
import 'complaints.dart';
import 'gate.dart';
import 'notices.dart';
import 'visitors.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.membership, required this.onLogout});
  final Membership membership;
  final VoidCallback onLogout;
  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int index = 0;

  @override
  Widget build(BuildContext context) {
    final m = widget.membership;
    final tabs = m.isGuard
        ? <(String, IconData, Widget)>[
            ('ગેટ', Icons.shield_outlined, const GateScreen()),
            ('નોટિસ', Icons.campaign_outlined, const NoticesScreen()),
          ]
        : <(String, IconData, Widget)>[
            ('બિલ', Icons.receipt_long_outlined, BillsScreen(membership: m)),
            ('મહેમાન', Icons.people_outline, const VisitorsScreen()),
            ('ફરિયાદ', Icons.build_outlined, ComplaintsScreen(membership: m)),
            ('નોટિસ', Icons.campaign_outlined, const NoticesScreen()),
          ];
    final current = index < tabs.length ? index : 0;
    return Scaffold(
      appBar: AppBar(
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(m.societyName, style: const TextStyle(fontSize: 18)),
          Text(m.isGuard ? 'ગાર્ડ' : (m.unitNumber != null ? 'ફ્લેટ ${m.unitNumber}' : (m.isOffice ? 'સોસાયટી ઓફિસ' : 'સભ્ય')),
              style: const TextStyle(fontSize: 13)),
        ]),
        actions: [
          IconButton(
            tooltip: 'Logout',
            icon: const Icon(Icons.logout),
            onPressed: () async {
              final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
                title: const Text('Logout કરવું છે?'),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('ના')),
                  FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('હા')),
                ],
              ));
              if (ok == true) widget.onLogout();
            },
          ),
        ],
      ),
      body: IndexedStack(index: current, children: [for (final t in tabs) t.$3]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: current,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: [for (final t in tabs) NavigationDestination(icon: Icon(t.$2), label: t.$1)],
      ),
    );
  }
}

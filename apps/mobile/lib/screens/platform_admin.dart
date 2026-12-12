import 'package:flutter/material.dart';

import '../localization.dart';
import '../unit_label_picker.dart';
import '../widgets.dart' show disposeLater;

typedef PlatformCreate = Future<void> Function(Map<String, dynamic> body);
typedef PlatformUpdate = Future<void> Function(String societyId, Map<String, dynamic> body);

class PlatformAdminScreen extends StatefulWidget {
  const PlatformAdminScreen({
    super.key,
    required this.societies,
    this.subscriptionRequests = const [],
    required this.onRefresh,
    required this.onCreate,
    required this.onUpdate,
    required this.onResolveRequest,
    required this.onOpenSociety,
    required this.onLogout,
  });
  final List<Map<String, dynamic>> societies;
  final List<Map<String, dynamic>> subscriptionRequests;
  final Future<void> Function(String requestId, String status) onResolveRequest;
  final Future<void> Function() onRefresh;
  final PlatformCreate onCreate;
  final PlatformUpdate onUpdate;
  final Future<void> Function(String societyId) onOpenSociety;
  final Future<void> Function() onLogout;
  @override
  State<PlatformAdminScreen> createState() => _PlatformAdminScreenState();
}

class _PlatformAdminScreenState extends State<PlatformAdminScreen> {
  bool busy = false;
  String? message;

  Future<void> _run(Future<void> Function() action, [String? success]) async {
    setState(() { busy = true; message = null; });
    try { await action(); if (mounted && success != null) setState(() => message = success); }
    catch (e) { if (mounted) setState(() => message = e.toString()); }
    finally { if (mounted) setState(() => busy = false); }
  }

  String? _required(String? value) => value == null || value.trim().isEmpty ? 'Required' : null;

  Future<void> _createSociety() async {
    final company = TextEditingController();
    final society = TextEditingController();
    final address = TextEditingController();
    final city = TextEditingController();
    final phone = TextEditingController(text: '+91');
    final flat = TextEditingController(text: 'A-101');
    var unitLabel = UnitLabel.presetOf('FLAT')!;
    try {
    final formKey = GlobalKey<FormState>();
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (context) => StatefulBuilder(builder: (context, setDialog) => AlertDialog(
      title: const Text('Create society'),
      content: SizedBox(width: 420, child: Form(key: formKey, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
        TextFormField(controller: company, decoration: const InputDecoration(labelText: 'Company name'), validator: _required),
        TextFormField(controller: society, decoration: const InputDecoration(labelText: 'Society name'), validator: _required),
        TextFormField(controller: address, decoration: const InputDecoration(labelText: 'Address'), validator: _required),
        TextFormField(controller: city, decoration: const InputDecoration(labelText: 'City')),
        TextFormField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Initial admin phone (+91...)'), validator: (v) => (v != null && RegExp(r'^\+[1-9][0-9]{7,14}$').hasMatch(v.trim())) ? null : 'Enter phone with country code'),
        const SizedBox(height: 16),
        UnitLabelPicker(initial: unitLabel, onChanged: (v) => setDialog(() => unitLabel = v)),
        const SizedBox(height: 8),
        TextFormField(controller: flat, decoration: InputDecoration(labelText: trWithUnit(context, 'Admin flat number', unitLabel)), validator: _required),
      ])))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () {
          if (!formKey.currentState!.validate()) return;
          Navigator.pop(context, {'companyName': company.text.trim(), 'societyName': society.text.trim(), 'address': address.text.trim(), 'city': city.text.trim(), 'state': 'Gujarat', 'isDemo': false, 'adminPhone': phone.text.trim(), 'flatNumber': flat.text.trim(), ...unitLabel.toJson()});
        }, child: const Text('Create')),
      ],
    )));
    if (body != null) await _run(() => widget.onCreate(body), 'Society created.');
    } finally {
      disposeLater([company, society, address, city, phone, flat]);
    }
  }

  Future<void> _changeStatus(Map<String, dynamic> item) async {
    final current = (item['status'] ?? 'pilot').toString();
    final selected = await showDialog<String>(context: context, builder: (context) => SimpleDialog(
      title: const Text('Society status'),
      children: ['pilot', 'active', 'suspended', 'archived'].map((status) => SimpleDialogOption(
        onPressed: () => Navigator.pop(context, status),
        child: Row(children: [if (status == current) const Icon(Icons.check, size: 18), const SizedBox(width: 8), Text(status.toUpperCase())]),
      )).toList(),
    ));
    final id = item['societyId']?.toString();
    if (selected != null && id != null && selected != current) await _run(() => widget.onUpdate(id, {'status': selected}), 'Society status updated.');
  }

  Future<void> _subscriptionAction(Map<String, dynamic> item, String action) async {
    final id = item['societyId']?.toString();
    if (id == null) return;
    var days = 365;
    if (action == 'extend') {
      final controller = TextEditingController(text: '365');
      try {
      final accepted = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
        title: const Text('Extend subscription'),
        content: TextField(controller: controller, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Additional days')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Extend')),
        ],
      ));
      if (accepted != true || !mounted) return;
      days = int.tryParse(controller.text.trim()) ?? 0;
      if (days < 1 || days > 3650) { if (mounted) setState(() => message = 'Enter between 1 and 3650 days.'); return; }
      } finally {
        disposeLater([controller]);
      }
    }
    await _run(() => widget.onUpdate(id, {'subscriptionAction': action, 'days': days}), 'Subscription updated.');
    await widget.onRefresh();
  }

  @override
  Widget build(BuildContext context) {
    final active = widget.societies.where((s) => s['status'] == 'active').length;
    final pilots = widget.societies.where((s) => s['status'] == 'pilot').length;
    return Scaffold(
      appBar: AppBar(title: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('DigiNest Platform'), Text('Super Admin', style: TextStyle(fontSize: 12, fontWeight: FontWeight.normal))]),
        actions: [IconButton(tooltip: 'Refresh', onPressed: busy ? null : () => _run(widget.onRefresh), icon: const Icon(Icons.refresh)), IconButton(tooltip: 'Logout', onPressed: busy ? null : widget.onLogout, icon: const Icon(Icons.logout))]),
      floatingActionButton: FloatingActionButton.extended(onPressed: busy ? null : _createSociety, icon: const Icon(Icons.add_business), label: const Text('Add society')),
      body: RefreshIndicator(onRefresh: widget.onRefresh, child: ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 128), children: [
        Card(child: Padding(padding: const EdgeInsets.all(18), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Platform overview', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)), const SizedBox(height: 14),
          Row(children: [
            Expanded(child: _Metric(label: 'Total societies', value: '${widget.societies.length}', icon: Icons.apartment)),
            Expanded(child: _Metric(label: 'Active', value: '$active', icon: Icons.check_circle_outline)),
            Expanded(child: _Metric(label: 'Pilot', value: '$pilots', icon: Icons.rocket_launch_outlined)),
          ]),
        ]))),
        if (message != null) Padding(padding: const EdgeInsets.symmetric(vertical: 8), child: Text(message!)),
        if (busy) const LinearProgressIndicator(),
        const Padding(padding: EdgeInsets.fromLTRB(4, 20, 4, 10), child: Text('Societies', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
        const Padding(padding: EdgeInsets.fromLTRB(4, 20, 4, 10), child: Text('Renewal Requests', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold))),
        if (widget.subscriptionRequests.isEmpty)
          const Card(child: Padding(padding: EdgeInsets.all(16), child: Text('No pending renewal requests.')))
        else
          ...widget.subscriptionRequests.map((request) => Card(
            margin: const EdgeInsets.only(bottom: 10),
            child: ListTile(
              leading: const CircleAvatar(child: Icon(Icons.support_agent)),
              title: Text((request['societyName'] ?? 'Society').toString(), style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text('${request['requestedBy'] ?? 'Society Admin'} · ${request['phone'] ?? ''}${request['message'] == null ? '' : '\n${request['message']}'}'),
              isThreeLine: true,
              trailing: PopupMenuButton<String>(
                enabled: !busy,
                onSelected: (choice) async {
                  if (choice == 'activate') {
                    final id = request['societyId']?.toString();
                    if (id != null) {
                      await _run(() => widget.onUpdate(id, {'subscriptionAction': 'activate', 'days': 365}), 'Annual plan activated for 1 year.');
                      await _run(() => widget.onResolveRequest(request['requestId'].toString(), 'approved'), 'Renewal request approved.');
                      await widget.onRefresh();
                    }
                  } else if (choice == 'reject') {
                    await _run(() => widget.onResolveRequest(request['requestId'].toString(), 'rejected'), 'Renewal request dismissed.');
                    await widget.onRefresh();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'activate', child: Text('Activate 1 year & approve')),
                  PopupMenuItem(value: 'reject', child: Text('Dismiss request')),
                ],
              ),
            ),
          )),
        if (widget.societies.isEmpty) const Card(child: Padding(padding: EdgeInsets.all(24), child: Text('No societies found. Use Add society to onboard the first one.')))
        else ...widget.societies.map((item) => Card(margin: const EdgeInsets.only(bottom: 10), child: ListTile(
          leading: const CircleAvatar(child: Icon(Icons.apartment)),
          title: Text((item['societyName'] ?? 'Unnamed society').toString(), maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
          onTap: null,
          subtitle: Text([(item['companyName'] ?? '').toString(), (item['city'] ?? '').toString(), 'Status: ${(item['status'] ?? 'unknown').toString().toUpperCase()}', 'Plan: ${(item['subscriptionStatus'] ?? 'PENDING_ACTIVATION').toString()}'].where((s) => s.isNotEmpty).join(' • '), maxLines: 4, overflow: TextOverflow.ellipsis),
          isThreeLine: true,
          dense: false,
          visualDensity: VisualDensity.standard,
          minVerticalPadding: 12,
          trailing: PopupMenuButton<String>(enabled: !busy, onSelected: (choice) { if (choice == 'status') { _changeStatus(item); } else { _subscriptionAction(item, choice); } }, itemBuilder: (_) => const [PopupMenuItem(value: 'status', child: Text('Change society status')), PopupMenuItem(value: 'activate', child: Text('Activate 1-year annual plan')), PopupMenuItem(value: 'extend', child: Text('Extend by days…')), PopupMenuItem(value: 'pause', child: Text('Pause subscription'))]),
        ))),
      ])),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value, required this.icon});
  final String label;
  final String value;
  final IconData icon;
  @override
  Widget build(BuildContext context) => Column(children: [Icon(icon, size: 22, color: Theme.of(context).colorScheme.primary), const SizedBox(height: 6), Text(value, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)), Text(label, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodySmall)]);
}

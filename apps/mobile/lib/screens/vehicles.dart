import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../api.dart';
import '../widgets.dart';

class VehiclesScreen extends StatefulWidget {
  const VehiclesScreen({super.key, required this.membership});
  final Membership membership;

  @override
  State<VehiclesScreen> createState() => _VehiclesScreenState();
}

class _VehiclesScreenState extends State<VehiclesScreen> {
  final search = TextEditingController();
  List<Map<String, dynamic>> items = [];
  List<Map<String, dynamic>> flats = [];
  bool loading = true;
  bool get isAdmin => widget.membership.role == 'society_admin';

  @override
  void initState() {
    super.initState();
    load();
    if (isAdmin) loadFlats();
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> load() async {
    try {
      final data = await Api.instance.get('/vehicles?search=${Uri.encodeQueryComponent(search.text)}') as Map;
      if (mounted) {
        setState(() {
          items = (data['items'] as List? ?? [])
              .map((e) => Map<String, dynamic>.from(e as Map))
              .toList();
          loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => loading = false);
    }
  }

  Future<void> loadFlats() async {
    try {
      final data = await Api.instance.get('/society/units/directory') as Map;
      if (mounted) {
        setState(() => flats = (data['items'] as List? ?? [])
            .map((e) => Map<String, dynamic>.from(e as Map))
            .toList());
      }
    } catch (_) {}
  }

  Future<void> addVehicle() async {
    var type = 'CAR';
    var unitId = widget.membership.unitId ?? '';
    final number = TextEditingController();
    final owner = TextEditingController(text: widget.membership.name ?? '');
    final phone = TextEditingController(text: widget.membership.json['phone']?.toString() ?? '');
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, refreshDialog) {
          final keyboardInset = MediaQuery.of(dialogContext).viewInsets.bottom;
          final screenHeight = MediaQuery.of(dialogContext).size.height;
          final availableHeight = (screenHeight - keyboardInset - 180)
              .clamp(180.0, screenHeight * 0.65);
          return AlertDialog(
            title: const Text('Add Vehicle'),
            content: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: availableHeight),
              child: SingleChildScrollView(
                padding: EdgeInsets.only(bottom: keyboardInset + 16),
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final option in ['CAR', 'BIKE', 'EV'])
                            ChoiceChip(
                              label: Text(option == 'CAR' ? 'Car' : option == 'BIKE' ? 'Bike' : 'EV'),
                              selected: type == option,
                              onSelected: (_) => refreshDialog(() => type = option),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (isAdmin)
                        DropdownButtonFormField<String>(isExpanded: true, 
                          initialValue: unitId.isEmpty ? null : unitId,
                          decoration: const InputDecoration(labelText: 'Select Flat'),
                          items: [
                            for (final f in flats)
                              DropdownMenuItem(
                                value: f['unitId'].toString(),
                                child: Text(f['unitNumber'].toString()),
                              ),
                          ],
                          onChanged: (v) => refreshDialog(() => unitId = v ?? ''),
                          validator: (v) => (v == null || v.isEmpty) ? 'Select a flat' : null,
                        ),
                      TextFormField(
                        controller: number,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(labelText: 'Vehicle Number', hintText: 'GJ 05 AB 1234'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter vehicle number' : null,
                      ),
                      TextFormField(
                        controller: owner,
                        decoration: const InputDecoration(labelText: 'Owner Name'),
                        validator: (v) => (v == null || v.trim().isEmpty) ? 'Enter owner name' : null,
                      ),
                      TextFormField(
                        controller: phone,
                        keyboardType: TextInputType.phone,
                        decoration: const InputDecoration(labelText: 'Phone Number'),
                        validator: (v) => (v == null || v.trim().length < 10) ? 'Enter valid phone number' : null,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
              FilledButton(
                onPressed: () {
                  if (formKey.currentState!.validate()) Navigator.pop(dialogContext, true);
                },
                child: const Text('Save'),
              ),
            ],
          );
        },
      ),
    );

    if (saved == true) {
      await attempt(
        context,
        () => Api.instance.post('/vehicles', {
          'vehicleNumber': number.text,
          'vehicleType': type,
          'ownerName': owner.text,
          'phoneNumber': phone.text,
          if (isAdmin) 'unitId': unitId,
        }),
        success: 'Vehicle added',
      );
      load();
    }
    number.dispose();
    owner.dispose();
    phone.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Padding(
        padding: const EdgeInsets.all(12),
        child: TextField(
          controller: search,
          onChanged: (_) => load(),
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search),
            hintText: 'Search vehicle no., flat or owner name',
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        ),
      ),
      Expanded(
        child: loading
            ? const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: load,
                child: items.isEmpty
                    ? ListView(children: const [SizedBox(height: 100), Center(child: Text('No vehicles registered yet'))])
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final v = items[i];
                          final mine = v['unitId'] == widget.membership.unitId;
                          final icon = v['vehicleType'] == 'CAR'
                              ? Icons.directions_car
                              : v['vehicleType'] == 'BIKE'
                                  ? Icons.two_wheeler
                                  : Icons.electric_car;
                          return Card(
                            child: ListTile(
                              leading: CircleAvatar(child: Icon(icon)),
                              title: Align(alignment: Alignment.centerLeft, child: PlateBadge(v['vehicleNumber']?.toString() ?? '')),
                              subtitle: Text('Flat ${v['flatNumber'] ?? ''} · ${v['ownerName'] ?? ''}'),
                              trailing: Wrap(
                                children: [
                                  IconButton(
                                    tooltip: 'Call',
                                    icon: const Icon(Icons.call, color: Colors.green),
                                    onPressed: () async {
                                      final uri = Uri(scheme: 'tel', path: v['phoneNumber']?.toString() ?? '');
                                      if (await canLaunchUrl(uri)) await launchUrl(uri);
                                    },
                                  ),
                                  if (isAdmin || mine)
                                    IconButton(
                                      tooltip: 'Delete',
                                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                                      onPressed: () async {
                                        final ok = await showDialog<bool>(
                                          context: context,
                                          builder: (ctx) => AlertDialog(
                                            title: const Text('Delete vehicle?'),
                                            content: Text(v['vehicleNumber']?.toString() ?? ''),
                                            actions: [
                                              TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
                                              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
                                            ],
                                          ),
                                        );
                                        if (ok == true) {
                                          await attempt(context, () async => Api.instance.delete('/vehicles/${v['id']}'), success: 'Vehicle deleted');
                                          load();
                                        }
                                      },
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
      ),
      if (!widget.membership.isGuard)
        SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          minimum: const EdgeInsets.only(bottom: 12),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: addVehicle,
                icon: const Icon(Icons.add),
                label: const Text('Add Vehicle'),
              ),
            ),
          ),
        ),
    ],
  );
}

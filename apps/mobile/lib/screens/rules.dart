import 'package:flutter/material.dart';
import '../api.dart';
import '../widgets.dart';
import 'office/office_widgets.dart' show box, showFormSheet;

class RulesScreen extends StatefulWidget {
  const RulesScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<RulesScreen> createState() => _RulesScreenState();
}
class _RulesScreenState extends State<RulesScreen> {
  bool loading = true;
  String? error;
  List<Map<String, dynamic>> items = [];
  bool get canManage => widget.membership.role == 'society_admin';
  static const categories = ['Parking', 'Maintenance', 'Gate & Security', 'General'];

  @override
  void initState() { super.initState(); load(); }
  Future<void> load() async {
    if (!mounted) return;
    setState(() { loading = true; error = null; });
    try {
      final data = jsonMap(await Api.instance.get('/rules'));
      if (mounted) setState(() { items = jsonItems(data); loading = false; });
    } catch (e) { if (mounted) setState(() { error = friendlyError(e); loading = false; }); }
  }
  Future<void> addRule() async {
    final title = TextEditingController(), description = TextEditingController();
    try {
    var category = categories.last;
    final ok = await showFormSheet<bool>(context, title: 'Add society rule', builder: (ctx, setSheet) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(controller: title, maxLength: 180, decoration: box('Rule title')),
        TextField(controller: description, minLines: 3, maxLines: 6, decoration: box('Description')),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(isExpanded: true, initialValue: category, decoration: box('Category'), items: categories.map((c) => DropdownMenuItem(value: c, child: Text(c))).toList(), onChanged: (v) { if (v != null) setSheet(() => category = v); }),
        const SizedBox(height: 12),
        FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Save rule')),
      ],
    ));
    if (ok != true || !mounted) return;
    if (title.text.trim().isEmpty || description.text.trim().isEmpty) { showMessage(context, 'Enter a title and description'); return; }
    final saved = await attempt(context, () => Api.instance.post('/rules', {'title': title.text.trim(), 'description': description.text.trim(), 'category': category}), success: 'Rule added.');
    if (saved) load();
    } finally {
      disposeLater([title, description]);
    }
  }
  Future<void> remove(Map<String, dynamic> rule) async {
    final confirmed = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(
      title: const Text('Delete this rule?'),
      content: Text(jsonText(rule['title']) ?? ''),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete'))],
    ));
    if (confirmed != true || !mounted) return;
    if (!mounted) return;
    final ok = await attempt(context, () => Api.instance.delete('/rules/${rule['ruleId']}'), success: 'Rule deleted.');
    if (ok) load();
  }
  @override
  Widget build(BuildContext context) {
    final grouped = <String, List<Map<String, dynamic>>>{};
    for (final item in items) { (grouped[jsonText(item['category']) ?? 'General'] ??= []).add(item); }
    return Scaffold(
      body: RefreshIndicator(onRefresh: load, child: loading ? const Center(child: CircularProgressIndicator()) : error != null
        ? ListView(children: [Padding(padding: const EdgeInsets.all(20), child: Text(error!))])
        : items.isEmpty ? ListView(children: const [SizedBox(height: 80), Center(child: Text('No society rules have been added yet.'))])
        : ListView(padding: const EdgeInsets.only(bottom: 100), children: [
          for (final category in categories) if ((grouped[category] ?? []).isNotEmpty) ...[
            Padding(padding: const EdgeInsets.fromLTRB(16, 18, 16, 6), child: Text(category, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
            for (final rule in grouped[category]!) Card(margin: const EdgeInsets.fromLTRB(12, 4, 12, 4), child: ListTile(
              title: Text(jsonText(rule['title']) ?? '', style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Padding(padding: const EdgeInsets.only(top: 6), child: Text(jsonText(rule['description']) ?? '')),
              trailing: canManage ? IconButton(tooltip: 'Delete rule', icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => remove(rule)) : null,
            )),
          ],
        ])),
      floatingActionButton: canManage ? SafeArea(child: Padding(padding: const EdgeInsets.only(bottom: 8), child: FloatingActionButton.extended(heroTag: 'rules-add', onPressed: addRule, icon: const Icon(Icons.add), label: const Text('Add Rule')))) : null,
    );
  }
}

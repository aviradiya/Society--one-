import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../api.dart';
import '../theme.dart';
import '../widgets.dart';
import '../localization.dart';
import 'office/office_widgets.dart' show shareToWhatsApp;

/// Pre-Approve Guest: create a QR pass for an expected visitor and see every pass made so far.
/// Only the pass form and the pass list live here — no Home widgets.
class GuestPassesScreen extends StatefulWidget {
  const GuestPassesScreen({super.key, required this.membership});
  final Membership membership;
  @override
  State<GuestPassesScreen> createState() => _GuestPassesScreenState();
}

class _GuestPassesScreenState extends State<GuestPassesScreen> {
  static const purposes = ['Guest', 'Delivery', 'Cab', 'Service'];

  final name = TextEditingController();
  final flat = TextEditingController();
  final vehicle = TextEditingController();
  String purpose = 'Guest';
  DateTime date = DateTime.now();
  TimeOfDay? time;
  bool sending = false;

  /// Passes shown in the list (server status merged with the codes saved on this phone).
  List<Map<String, dynamic>> passes = [];
  bool loading = true;
  bool offline = false;

  bool get isAdmin => widget.membership.role == 'society_admin';
  String get _storageKey => 'diginest_guest_passes_${widget.membership.societyId}';

  @override
  void initState() {
    super.initState();
    // The resident's own flat / house is filled in; residents cannot change it (the server uses their unit).
    flat.text = widget.membership.unitNumber ?? '';
    _load();
  }

  @override
  void dispose() {
    name.dispose();
    flat.dispose();
    vehicle.dispose();
    super.dispose();
  }

  static String _isoDay(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static const _monthNames = <String, List<String>>{
    'en': ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
    'gu': ['જાન્યુ', 'ફેબ્રુ', 'માર્ચ', 'એપ્રિલ', 'મે', 'જૂન', 'જુલાઈ', 'ઑગસ્ટ', 'સપ્ટે', 'ઑક્ટો', 'નવે', 'ડિસે'],
    'hi': ['जन', 'फ़र', 'मार्च', 'अप्रैल', 'मई', 'जून', 'जुल', 'अग', 'सित', 'अक्टू', 'नव', 'दिस'],
    'mr': ['जाने', 'फेब्रु', 'मार्च', 'एप्रिल', 'मे', 'जून', 'जुलै', 'ऑग', 'सप्टें', 'ऑक्टो', 'नोव्हें', 'डिसें'],
  };

  /// "11 Dec 2026" / "11 ડિસે 2026" in the app language.
  static String _prettyDay(String? iso, [String language = 'en']) {
    final d = DateTime.tryParse(iso ?? '');
    if (d == null) return iso ?? '';
    final months = _monthNames[language] ?? _monthNames['en']!;
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  /// Server lists send 'guest'; labels are keyed 'Guest'.
  static String _cap(String v) => v.isEmpty ? v : v[0].toUpperCase() + v.substring(1);

  static String _lang(BuildContext context) => Localizations.localeOf(context).languageCode;

  /// "Valid date" text: day, plus the expected time if one was chosen.
  String _validText(BuildContext context, Map<String, dynamic> p) =>
      '${_prettyDay(p['validDate']?.toString(), _lang(context))}${p['expectedTime'] != null ? ' · ${p['expectedTime']}' : ''}';

  // ── Codes are stored hashed on the server, so this phone keeps the codes it created. ──

  Future<Map<String, Map<String, dynamic>>> _readLocal() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_storageKey);
      if (raw == null) return {};
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      return {
        for (final e in decoded.entries)
          if (e.value is Map) e.key.toString(): Map<String, dynamic>.from(e.value as Map),
      };
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeLocal(Map<String, Map<String, dynamic>> data) async {
    try {
      // Keep the newest 60 passes only.
      final entries = data.entries.toList()
        ..sort((a, b) => '${b.value['createdAt'] ?? ''}'.compareTo('${a.value['createdAt'] ?? ''}'));
      final trimmed = {for (final e in entries.take(60)) e.key: e.value};
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_storageKey, jsonEncode(trimmed));
    } catch (_) {
      // The pass still works at the gate even if this phone cannot save it.
    }
  }

  String _localStatus(Map<String, dynamic> p) {
    final valid = DateTime.tryParse('${p['validDate'] ?? ''}');
    if (valid == null) return 'ACTIVE';
    final today = DateTime.now();
    return DateTime(valid.year, valid.month, valid.day).isBefore(DateTime(today.year, today.month, today.day)) ? 'EXPIRED' : 'ACTIVE';
  }

  Future<void> _load() async {
    final local = await _readLocal();
    final merged = <Map<String, dynamic>>[];
    var serverOk = false;
    try {
      final data = await Api.instance.get('/visitors/passes?pageSize=50') as Map;
      final items = (data['items'] as List? ?? const []).whereType<Map>().map((e) => Map<String, dynamic>.from(e));
      final seen = <String>{};
      for (final item in items) {
        final id = '${item['id']}';
        seen.add(id);
        merged.add({...?local[id], ...item});
      }
      // Passes this phone made but the server did not list (older page): keep showing them.
      for (final e in local.entries) {
        if (!seen.contains(e.key)) merged.add({...e.value, 'status': e.value['status'] ?? _localStatus(e.value)});
      }
      serverOk = true;
    } catch (_) {
      for (final e in local.values) {
        merged.add({...e, 'status': _localStatus(e)});
      }
    }
    merged.sort((a, b) {
      final byDate = '${b['validDate'] ?? ''}'.compareTo('${a['validDate'] ?? ''}');
      return byDate != 0 ? byDate : '${b['createdAt'] ?? ''}'.compareTo('${a['createdAt'] ?? ''}');
    });
    if (!mounted) return;
    setState(() {
      passes = merged;
      loading = false;
      offline = !serverOk;
    });
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: date,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: now.add(const Duration(days: 30)),
    );
    if (picked != null) setState(() => date = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: time ?? TimeOfDay.now());
    if (picked != null) setState(() => time = picked);
  }

  Future<void> _generate() async {
    FocusScope.of(context).unfocus();
    if (name.text.trim().isEmpty) {
      showMessage(context, tr(context, 'Enter the guest name'));
      return;
    }
    if (isAdmin && flat.text.trim().isEmpty) {
      showMessage(context, tr(context, 'Enter the flat number'));
      return;
    }
    final expectedTime = time?.format(context);
    setState(() => sending = true);
    try {
      final result = Map<String, dynamic>.from(await Api.instance.post('/visitors/pre-approve', {
        'visitorName': name.text.trim(),
        'purpose': purpose,
        'validDate': _isoDay(date),
        if (isAdmin) 'flatNumber': flat.text.trim().toUpperCase(),
      }) as Map);
      final pass = <String, dynamic>{
        ...result,
        'validDate': result['validDate'] ?? _isoDay(date),
        'expectedTime': expectedTime,
        'vehicleNumber': vehicle.text.trim().isEmpty ? null : formatPlate(vehicle.text),
        'createdAt': DateTime.now().toIso8601String(),
        'status': 'ACTIVE',
      };
      final local = await _readLocal();
      local['${pass['id']}'] = pass;
      await _writeLocal(local);
      if (!mounted) return;
      setState(() {
        sending = false;
        name.clear();
        flat.text = widget.membership.unitNumber ?? '';
        vehicle.clear();
        purpose = 'Guest';
        time = null;
        date = DateTime.now();
      });
      await _load();
      if (mounted) await _showPass(pass);
    } catch (e) {
      if (mounted) {
        setState(() => sending = false);
        showMessage(context, '${tr(context, 'Could not create pass')}: $e');
      }
    }
  }

  /// WhatsApp message in the app language (Gujarati when ગુ is selected).
  String _shareText(BuildContext context, Map<String, dynamic> p) {
    String t(String english) => tr(context, english);
    final lines = <String>[
      '*${t('DigiNest Visitor Pass')}*',
      '${t('Society:')} ${widget.membership.societyName}',
      '${t('Flat / House No.:')} ${p['flatNumber'] ?? ''}',
      '${t('Visitor:')} ${p['visitorName'] ?? ''}',
      '${t('Purpose:')} ${t(_cap('${p['purpose'] ?? ''}'))}',
      '${t('Valid date:')} ${_validText(context, p)}',
      if (p['vehicleNumber'] != null) '${t('Vehicle:')} ${p['vehicleNumber']}',
      '${t('Pass Code:')} *${p['passCode']}*',
      '',
      t('Show this QR code or pass code at the society gate.'),
    ];
    return lines.join('\n');
  }

  /// One "label: value" line on the pass card.
  Widget _passRow(String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 4, child: Text(label, style: const TextStyle(color: textMuted, fontSize: 13))),
          const SizedBox(width: 8),
          Expanded(flex: 6, child: Text(value, style: const TextStyle(color: textStrong, fontWeight: FontWeight.w600, fontSize: 14))),
        ]),
      );

  /// Saves the pass card (inside [boundaryKey]) as a PNG and opens the share sheet with
  /// the image and the pass text, so the guest gets a scannable QR on WhatsApp.
  Future<void> _sharePassImage(BuildContext ctx, GlobalKey boundaryKey, Map<String, dynamic> p) async {
    final text = _shareText(ctx, p);
    try {
      final boundary = boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('Pass is not on screen');
      final image = await boundary.toImage(pixelRatio: 3);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      if (bytes == null) throw StateError('Could not draw the pass');
      final dir = await getTemporaryDirectory();
      final safeName = '${p['visitorName'] ?? 'guest'}'.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      final file = File('${dir.path}/DigiNest_Pass_${safeName}_${p['passCode'] ?? ''}.png');
      await file.writeAsBytes(bytes.buffer.asUint8List(), flush: true);
      await Share.shareXFiles([XFile(file.path, mimeType: 'image/png')], text: text, subject: 'DigiNest Visitor Pass');
    } catch (_) {
      // Image could not be made: still send the pass code as text.
      if (ctx.mounted) await shareToWhatsApp(ctx, text);
    }
  }

  Future<void> _showPass(Map<String, dynamic> p, {bool autoShare = false}) async {
    final code = p['passCode']?.toString();
    final qr = p['qrPayload']?.toString();
    final boundaryKey = GlobalKey();
    var shareStarted = false;
    await showDialog<void>(
      context: context,
      builder: (ctx) {
        // Whole pass in one scrollable column, buttons included, so nothing is cut on small phones.
        final qrSize = (MediaQuery.sizeOf(ctx).width * 0.5).clamp(140.0, 200.0);
        if (autoShare && code != null && !shareStarted) {
          shareStarted = true;
          // Let the dialog open and paint the QR before taking the picture.
          Future<void>.delayed(const Duration(milliseconds: 450), () {
            if (ctx.mounted) _sharePassImage(ctx, boundaryKey, p);
          });
        }
        return Dialog(
          insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              // Everything in this boundary becomes the shared PNG.
              RepaintBoundary(
                key: boundaryKey,
                child: Container(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 14),
                  decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: cardBorder)),
                  child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      const DigiNestMark(size: 26),
                      const SizedBox(width: 8),
                      Flexible(child: Text(tr(ctx, 'DigiNest Visitor Pass'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: textStrong))),
                    ]),
                    const SizedBox(height: 10),
                    if (qr != null) Center(child: QrImageView(data: qr, size: qrSize, backgroundColor: Colors.white)),
                    const SizedBox(height: 4),
                    Text(tr(ctx, 'Pass Code:'), textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: textMuted)),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(code ?? '—', maxLines: 1, style: const TextStyle(fontSize: 32, fontWeight: FontWeight.bold, letterSpacing: 5, color: textStrong)),
                    ),
                    const Divider(height: 18),
                    _passRow(tr(ctx, 'Society:'), widget.membership.societyName),
                    _passRow(tr(ctx, 'Flat / House No.:'), '${p['flatNumber'] ?? ''}'),
                    _passRow(tr(ctx, 'Visitor:'), '${p['visitorName'] ?? ''}'),
                    _passRow(tr(ctx, 'Purpose:'), tr(ctx, _cap('${p['purpose'] ?? ''}'))),
                    _passRow(tr(ctx, 'Valid date:'), _validText(ctx, p)),
                    if (p['vehicleNumber'] != null) ...[
                      const SizedBox(height: 4),
                      Center(child: PlateBadge(p['vehicleNumber'].toString())),
                    ],
                    const SizedBox(height: 10),
                    Text(tr(ctx, 'Show this QR code or pass code at the society gate.'),
                        textAlign: TextAlign.center, style: const TextStyle(fontSize: 12, color: textMuted, fontWeight: FontWeight.w600)),
                  ]),
                ),
              ),
              const SizedBox(height: 14),
              if (code != null)
                FilledButton.icon(
                  style: FilledButton.styleFrom(backgroundColor: const Color(0xFF128C4A), padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: () => _sharePassImage(ctx, boundaryKey, p),
                  icon: const Icon(Icons.share),
                  label: FittedBox(fit: BoxFit.scaleDown, child: Text(tr(ctx, 'Share on WhatsApp'), maxLines: 1, softWrap: false)),
                ),
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'Close'))),
            ]),
          ),
        );
      },
    );
  }

  Widget _formCard() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 12, 12, 4),
      decoration: elevatedCardDecoration(),
      padding: const EdgeInsets.all(16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Container(
            padding: const EdgeInsets.all(9),
            decoration: BoxDecoration(color: brandBlue.withValues(alpha: 0.10), borderRadius: BorderRadius.circular(12)),
            child: const Icon(Icons.qr_code_2, color: brandBlue),
          ),
          const SizedBox(width: 12),
          Expanded(child: Text(tr(context, '+ Pre-Approve Guest'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
        ]),
        const SizedBox(height: 4),
        Text(tr(context, 'Create a QR pass for an expected visitor. The guard scans it or types the code.'), style: const TextStyle(color: Color(0xFF52605B))),
        const SizedBox(height: 14),
        TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr(context, 'Guest name *'))),
        if (isAdmin || flat.text.isNotEmpty) ...[
          const SizedBox(height: 12),
          TextField(
            controller: flat,
            readOnly: !isAdmin,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: tr(context, 'Flat number *'),
              hintText: 'A-101',
              prefixIcon: const Icon(Icons.home_outlined),
              suffixIcon: isAdmin ? null : const Icon(Icons.lock_outline, size: 18),
            ),
          ),
        ],
        const SizedBox(height: 12),
        Text(tr(context, 'Purpose'), style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(spacing: 8, runSpacing: 4, children: [
          for (final p in purposes)
            ChoiceChip(label: Text(tr(context, p)), selected: purpose == p, onSelected: (_) => setState(() => purpose = p)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
              onPressed: _pickDate,
              icon: const Icon(Icons.event, size: 18),
              label: Text(_prettyDay(_isoDay(date), _lang(context)), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 10)),
              onPressed: _pickTime,
              icon: const Icon(Icons.schedule, size: 18),
              label: Text(time == null ? tr(context, 'Any time') : time!.format(context), maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis),
            ),
          ),
        ]),
        const SizedBox(height: 12),
        TextField(controller: vehicle, textCapitalization: TextCapitalization.characters, decoration: InputDecoration(labelText: tr(context, 'Vehicle No. (optional)'), hintText: 'GJ05AD1414')),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: sending ? null : _generate,
          icon: sending
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.qr_code_2),
          label: Text(tr(context, sending ? 'Creating…' : 'Generate QR Pass'), maxLines: 1, softWrap: false),
        ),
      ]),
    );
  }

  Widget _passTile(Map<String, dynamic> p) {
    final status = '${p['status'] ?? 'ACTIVE'}'.toUpperCase();
    final (Color color, String label) = switch (status) {
      'USED' => (const Color(0xFF16A34A), 'Checked in'),
      'EXPIRED' => (const Color(0xFF94A3B8), 'Expired'),
      _ => (brandAmber, 'Active'),
    };
    final code = p['passCode']?.toString();
    final qr = p['qrPayload']?.toString();
    return AccentCard(
      accent: color,
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      onTap: code == null ? null : () => _showPass(p),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (qr != null)
              Container(
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(border: Border.all(color: cardBorder), borderRadius: BorderRadius.circular(8)),
                child: QrImageView(data: qr, size: 64, padding: const EdgeInsets.all(4), backgroundColor: Colors.white),
              )
            else
              Container(
                margin: const EdgeInsets.only(right: 12),
                width: 64, height: 64,
                decoration: BoxDecoration(color: const Color(0xFFF0F2EE), borderRadius: BorderRadius.circular(8)),
                child: const Icon(Icons.qr_code_2, color: Color(0xFF94A3B8), size: 34),
              ),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${p['visitorName'] ?? ''}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 2),
                Text(
                  [if (p['purpose'] != null) tr(context, _cap('${p['purpose']}')), if (p['flatNumber'] != null) '${tr(context, 'Flat')} ${p['flatNumber']}'].join(' · '),
                  style: const TextStyle(color: Color(0xFF52605B)),
                ),
                Text(
                  _validText(context, p),
                  style: const TextStyle(color: Color(0xFF52605B), fontSize: 13),
                ),
                const SizedBox(height: 4),
                Text(code == null ? '${tr(context, 'PIN')}: ${tr(context, 'on the phone that created it')}' : '${tr(context, 'PIN')}: $code',
                    style: TextStyle(fontWeight: FontWeight.w700, letterSpacing: code == null ? 0.0 : 2.0, fontSize: code == null ? 12.0 : 15.0)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(20)),
              child: Text(tr(context, label), maxLines: 1, softWrap: false, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w700)),
            ),
          ]),
          if (p['vehicleNumber'] != null) ...[
            const SizedBox(height: 8),
            Align(alignment: Alignment.centerLeft, child: PlateBadge(p['vehicleNumber'].toString())),
          ],
          if (code != null && status == 'ACTIVE')
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                style: TextButton.styleFrom(foregroundColor: const Color(0xFF128C4A)),
                onPressed: () => _showPass(p, autoShare: true),
                icon: const Icon(Icons.share, size: 18),
                label: Text(tr(context, 'Share on WhatsApp'), maxLines: 1, softWrap: false),
              ),
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: EdgeInsets.only(bottom: 36 + MediaQuery.viewPaddingOf(context).bottom), children: [
        _formCard(),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 2),
          child: Row(children: [
            Expanded(child: Text(tr(context, 'Active & Past Guest Passes'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
            Text('${passes.length}', style: const TextStyle(color: Color(0xFF52605B), fontWeight: FontWeight.w600)),
          ]),
        ),
        if (offline && !loading)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Text(tr(context, 'Showing passes saved on this phone. Pull down to refresh.'), style: const TextStyle(color: Color(0xFF52605B), fontSize: 12)),
          ),
        if (loading)
          const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
        else if (passes.isEmpty)
          Padding(
            padding: const EdgeInsets.all(32),
            child: Text(tr(context, 'No guest passes yet. Create one above.'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF52605B))),
          )
        else
          for (final p in passes) _passTile(p),
      ]),
    );
  }
}

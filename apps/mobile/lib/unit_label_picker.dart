import 'package:flutter/material.dart';

import 'localization.dart';

/// "Unit Type / Label" (રહેઠાણનો પ્રકાર): quick chips for Flat, Bungalow, House and Row-House,
/// plus two text boxes where the Society Admin can type any word of their own.
/// Used on Society Profile and on every "create society" form.
class UnitLabelPicker extends StatefulWidget {
  const UnitLabelPicker({super.key, required this.initial, required this.onChanged});

  final UnitLabel initial;
  final ValueChanged<UnitLabel> onChanged;

  @override
  State<UnitLabelPicker> createState() => _UnitLabelPickerState();
}

class _UnitLabelPickerState extends State<UnitLabelPicker> {
  late UnitLabel value = widget.initial;
  late final gu = TextEditingController(text: widget.initial.gu);
  late final en = TextEditingController(text: widget.initial.en);

  @override
  void dispose() {
    gu.dispose();
    en.dispose();
    super.dispose();
  }

  void _set(UnitLabel next) {
    setState(() => value = next);
    widget.onChanged(next);
  }

  void _pick(UnitLabel preset) {
    gu.text = preset.gu;
    en.text = preset.en;
    _set(preset);
  }

  /// Typed words: a preset if they match one exactly, otherwise CUSTOM.
  void _typed() {
    final g = gu.text.trim();
    final e = en.text.trim();
    for (final p in UnitLabel.presets) {
      if ((g.isEmpty || g == p.gu) && (e.isEmpty || e.toLowerCase() == p.en.toLowerCase()) && (g.isNotEmpty || e.isNotEmpty)) {
        _set(UnitLabel(type: p.type, gu: g.isEmpty ? p.gu : g, en: e.isEmpty ? p.en : e));
        return;
      }
    }
    if (g.isEmpty && e.isEmpty) {
      _set(UnitLabel.fallback);
      return;
    }
    _set(UnitLabel(type: 'CUSTOM', gu: g.isEmpty ? e : g, en: e.isEmpty ? g : e));
  }

  @override
  Widget build(BuildContext context) {
    final language = Localizations.localeOf(context).languageCode;
    final word = value.forLanguage(language);
    final preview = [
      trWithUnit(context, 'Flats & Members', value),
      trWithUnit(context, 'Add flat', value),
      '$word 35',
    ].join('  ·  ');
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      Text(tr(context, 'Unit Type / Label'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
      const SizedBox(height: 2),
      Text(tr(context, 'Choose one, or type your own word'), style: const TextStyle(color: Colors.black54)),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 4, children: [
        for (final p in UnitLabel.presets)
          ChoiceChip(
            label: Text('${p.gu} / ${p.en}'),
            selected: value.type == p.type && value.gu == p.gu,
            onSelected: (_) => _pick(p),
          ),
      ]),
      const SizedBox(height: 12),
      TextField(
        controller: gu,
        maxLength: 40,
        onChanged: (_) => _typed(),
        decoration: InputDecoration(
          labelText: tr(context, 'Custom label (Gujarati)'),
          hintText: 'વિલા, ટેનામેન્ટ, દુકાન…',
          border: const OutlineInputBorder(),
          counterText: '',
        ),
      ),
      const SizedBox(height: 10),
      TextField(
        controller: en,
        maxLength: 40,
        textCapitalization: TextCapitalization.words,
        onChanged: (_) => _typed(),
        decoration: InputDecoration(
          labelText: tr(context, 'Custom label (English)'),
          hintText: 'Villa, Tenement, Shop…',
          border: const OutlineInputBorder(),
          counterText: '',
        ),
      ),
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.primaryContainer.withValues(alpha: 0.5),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text('${tr(context, 'Shown in the app as:')} $preview', style: const TextStyle(fontSize: 13)),
      ),
      if (!value.hasFloors)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(tr(context, 'The Floor field is hidden for this type.'), style: const TextStyle(fontSize: 12, color: Colors.black54)),
        ),
    ]);
  }
}

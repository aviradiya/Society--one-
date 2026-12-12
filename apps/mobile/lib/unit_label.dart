import 'package:flutter/widgets.dart';

/// What a society calls its homes: Flat, Bungalow, House, Row-House, or any word the
/// Society Admin types. Saved per society on the server (unitType / unitLabelGu / unitLabelEn)
/// and shown everywhere the app used to say "Flat": tr() swaps the word in every language.
class UnitLabel {
  const UnitLabel({required this.type, required this.gu, required this.en});

  /// FLAT, BUNGALOW, HOUSE, ROW_HOUSE or CUSTOM.
  final String type;
  final String gu;
  final String en;

  /// Nothing saved yet: "House" / "મકાન".
  static const fallback = UnitLabel(type: 'HOUSE', gu: 'મકાન', en: 'House');

  /// The four quick-select chips, in the order they are shown.
  static const presets = <UnitLabel>[
    UnitLabel(type: 'FLAT', gu: 'ફ્લેટ', en: 'Flat'),
    UnitLabel(type: 'BUNGALOW', gu: 'બંગલો', en: 'Bungalow'),
    UnitLabel(type: 'HOUSE', gu: 'મકાન', en: 'House'),
    UnitLabel(type: 'ROW_HOUSE', gu: 'રો-હાઉસ', en: 'Row-House'),
  ];

  static const _hindi = {'FLAT': 'फ्लैट', 'BUNGALOW': 'बंगला', 'HOUSE': 'मकान', 'ROW_HOUSE': 'रो-हाउस'};
  static const _marathi = {'FLAT': 'फ्लॅट', 'BUNGALOW': 'बंगला', 'HOUSE': 'घर', 'ROW_HOUSE': 'रो-हाऊस'};

  static UnitLabel? presetOf(String type) {
    for (final p in presets) {
      if (p.type == type) return p;
    }
    return null;
  }

  /// From a /society/me or /me/societies reply. Missing or blank fields fall back sensibly.
  factory UnitLabel.fromJson(Object? json) {
    if (json is! Map) return fallback;
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;
    final type = text(json['unitType'])?.toUpperCase();
    final gu = text(json['unitLabelGu']);
    final en = text(json['unitLabelEn']);
    final preset = type == null ? null : presetOf(type);
    if (preset != null) return UnitLabel(type: preset.type, gu: gu ?? preset.gu, en: en ?? preset.en);
    if (gu != null || en != null) return UnitLabel(type: 'CUSTOM', gu: gu ?? en!, en: en ?? gu!);
    return fallback;
  }

  Map<String, dynamic> toJson() => {'unitType': type, 'unitLabelGu': gu, 'unitLabelEn': en};

  /// Flats have floors; bungalows, houses and row-houses do not. Custom words keep floors optional.
  bool get hasFloors => type == 'FLAT' || type == 'CUSTOM';

  /// The word in the app's language. Hindi and Marathi use their own word for a preset type,
  /// and the English word for a custom one.
  String forLanguage(String language) => switch (language) {
        'gu' => gu,
        'hi' => _hindi[type] ?? en,
        'mr' => _marathi[type] ?? en,
        _ => en,
      };

  @override
  bool operator ==(Object other) => other is UnitLabel && other.type == type && other.gu == gu && other.en == en;
  @override
  int get hashCode => Object.hash(type, gu, en);
}

/// The signed-in society's unit label. Set after /society/me loads, reset on logout.
final ValueNotifier<UnitLabel> societyUnitLabel = ValueNotifier(UnitLabel.fallback);

/// Put above the app's screens: every widget that shows a translated text rebuilds when the
/// Society Admin changes the unit label (tr() depends on this scope).
class UnitLabelScope extends InheritedNotifier<ValueNotifier<UnitLabel>> {
  UnitLabelScope({super.key, required super.child}) : super(notifier: societyUnitLabel);

  static UnitLabel of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<UnitLabelScope>();
    return scope?.notifier?.value ?? societyUnitLabel.value;
  }
}

/// The society's unit word in the current language, e.g. "બંગલો" or "Bungalow".
/// (Flutter's version of a `useUnitLabel()` hook: call it inside build.)
String useUnitLabel(BuildContext context) {
  final language = Localizations.maybeLocaleOf(context)?.languageCode ?? 'en';
  return UnitLabelScope.of(context).forLanguage(language);
}

/// Whether the Floor / માળ field should be shown for this society.
bool unitHasFloors(BuildContext context) => UnitLabelScope.of(context).hasFloors;

// ───────────────────────── Swapping the word inside texts ─────────────────────────

String _upperFirst(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// "Bungalow" → "bungalow" mid-sentence; leaves words like "PG" or "B-Type" alone.
String _lowerFirst(String s) {
  if (s.length < 2) return s.toLowerCase();
  final second = s[1];
  final secondIsLower = second.toLowerCase() == second && second.toUpperCase() != second;
  return secondIsLower ? s[0].toLowerCase() + s.substring(1) : s;
}

String _englishPlural(String s) {
  final lower = s.toLowerCase();
  if (lower.endsWith('s') || lower.endsWith('x') || lower.endsWith('ch') || lower.endsWith('sh')) {
    return lower.endsWith('s') ? s : '${s}es';
  }
  if (lower.length > 1 && lower.endsWith('y') && !'aeiou'.contains(lower[lower.length - 2])) {
    return '${s.substring(0, s.length - 1)}ies';
  }
  return '${s}s';
}

/// Gujarati / Devanagari vowel signs that may follow "ફ્લેટ" (e.g. "ફ્લેટે"): when the new word
/// already ends in a vowel ("બંગલો"), the sign becomes a full vowel ("બંગલોએ").
const _independentVowel = <String, String>{
  // Gujarati
  'ા': 'આ', 'િ': 'ઇ', 'ી': 'ઈ', 'ુ': 'ઉ', 'ૂ': 'ઊ', 'ૃ': 'ઋ', 'ે': 'એ', 'ૈ': 'ઐ', 'ો': 'ઓ', 'ૌ': 'ઔ', 'ૅ': 'ઍ', 'ૉ': 'ઑ',
  // Devanagari (Hindi, Marathi)
  'ा': 'आ', 'ि': 'इ', 'ी': 'ई', 'ु': 'उ', 'ू': 'ऊ', 'ृ': 'ऋ', 'े': 'ए', 'ै': 'ऐ', 'ो': 'ओ', 'ौ': 'औ', 'ॅ': 'ऍ', 'ॉ': 'ऑ',
};

bool _endsWithVowel(String word) {
  if (word.isEmpty) return false;
  final last = word.substring(word.length - 1);
  if (_independentVowel.containsKey(last) || _independentVowel.containsValue(last)) return true;
  final code = last.codeUnitAt(0);
  // Latin words: a vowel sign after them is meaningless, so treat them as ending in a vowel too.
  return code < 0x0900;
}

String _replaceIndic(String text, String pattern, String word) {
  return text.replaceAllMapped(RegExp('$pattern([ા-ૌा-ौ])?'), (m) {
    final sign = m[1];
    if (sign == null) return word;
    return _endsWithVowel(word) ? '$word${_independentVowel[sign] ?? ''}' : '$word$sign';
  });
}

/// Replaces "Flat / ફ્લેટ / फ्लैट / फ्लॅट" (and the older "Flat / House" wording) with the society's word.
final _anyUnitWord = RegExp('[Ff]lat|FLAT|ફ્લેટ|फ्लैट|फ्लॅट');

String applyUnitLabel(String text, String language, UnitLabel label) {
  if (!text.contains(_anyUnitWord)) return text;
  final word = label.forLanguage(language);
  var out = text;
  if (language == 'gu' || language == 'hi' || language == 'mr') {
    out = out
        .replaceAll(RegExp('ફ્લેટ / (મકાન|ઘર)'), word)
        .replaceAll(RegExp('फ्लैट / (मकान|घर)'), word)
        .replaceAll(RegExp('फ्लॅट / (घरे|घर)'), word);
    out = _replaceIndic(out, 'ફ્લેટ', word);
    out = _replaceIndic(out, 'फ्लैट', word);
    out = _replaceIndic(out, 'फ्लॅट', word);
    // English words left inside a translation, e.g. "the Flats tab".
    out = out.replaceAll(RegExp(r'\b[Ff]lats?\b'), word);
    return out;
  }
  final cap = _upperFirst(word);
  final low = _lowerFirst(word);
  final plural = _englishPlural(cap);
  final pluralLow = _englishPlural(low);
  out = out
      .replaceAll('Flats / Houses', plural)
      .replaceAll('Flat / House No.', '$cap No.')
      .replaceAll('Flat / House numbers', '$cap numbers')
      .replaceAll(RegExp('Flat / [Hh]ouse number'), '$cap number')
      .replaceAll('flat / house number', '$low number')
      .replaceAll('No flat / house', 'No $low')
      .replaceAll(RegExp(r'\bFLATS\b'), _englishPlural(word.toUpperCase()))
      .replaceAll(RegExp(r'\bFLAT\b'), word.toUpperCase())
      .replaceAll(RegExp(r'\bFlats\b'), plural)
      .replaceAll(RegExp(r'\bflats\b'), pluralLow)
      .replaceAll(RegExp(r'\bFlat\b'), cap)
      .replaceAll(RegExp(r'\bflat\b'), low);
  return out;
}

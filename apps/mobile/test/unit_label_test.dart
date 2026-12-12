import 'package:flutter_test/flutter_test.dart';
import 'package:society_one/unit_label.dart';

void main() {
  final bungalow = UnitLabel.presetOf('BUNGALOW')!;
  final house = UnitLabel.presetOf('HOUSE')!;
  final rowHouse = UnitLabel.presetOf('ROW_HOUSE')!;
  const villa = UnitLabel(type: 'CUSTOM', gu: 'વિલા', en: 'Villa');

  group('UnitLabel.fromJson', () {
    test('nothing saved → House / મકાન', () {
      expect(UnitLabel.fromJson(null), UnitLabel.fallback);
      expect(UnitLabel.fromJson({'unitType': null, 'unitLabelGu': ' '}), UnitLabel.fallback);
      expect(UnitLabel.fallback.gu, 'મકાન');
      expect(UnitLabel.fallback.en, 'House');
    });

    test('preset type fills missing words; custom words are kept', () {
      expect(UnitLabel.fromJson({'unitType': 'bungalow'}), bungalow);
      expect(UnitLabel.fromJson({'unitType': 'CUSTOM', 'unitLabelGu': 'વિલા', 'unitLabelEn': 'Villa'}), villa);
      expect(UnitLabel.fromJson({'unitLabelEn': 'Villa'}).gu, 'Villa');
    });

    test('only flats (and custom words) have floors', () {
      expect(UnitLabel.presetOf('FLAT')!.hasFloors, isTrue);
      expect(bungalow.hasFloors, isFalse);
      expect(house.hasFloors, isFalse);
      expect(rowHouse.hasFloors, isFalse);
      expect(villa.hasFloors, isTrue);
    });
  });

  group('applyUnitLabel', () {
    test('Gujarati', () {
      expect(applyUnitLabel('ફ્લેટ / મકાન અને સભ્યો', 'gu', bungalow), 'બંગલો અને સભ્યો');
      expect(applyUnitLabel('ફ્લેટ અને સભ્યો', 'gu', bungalow), 'બંગલો અને સભ્યો');
      expect(applyUnitLabel('ફ્લેટ ઉમેરો', 'gu', bungalow), 'બંગલો ઉમેરો');
      expect(applyUnitLabel('ફ્લેટ / ઘર નંબર પસંદ કરો', 'gu', rowHouse), 'રો-હાઉસ નંબર પસંદ કરો');
      expect(applyUnitLabel('ટિપ: પહેલાં Flats ટેબમાં ફ્લેટ ઉમેરો.', 'gu', bungalow), 'ટિપ: પહેલાં બંગલો ટેબમાં બંગલો ઉમેરો.');
      // A vowel sign after the word stays readable.
      expect(applyUnitLabel('આભાર. તમારા ફ્લેટે મત આપ્યો.', 'gu', bungalow), 'આભાર. તમારા બંગલોએ મત આપ્યો.');
      expect(applyUnitLabel('આભાર. તમારા ફ્લેટે મત આપ્યો.', 'gu', house), 'આભાર. તમારા મકાને મત આપ્યો.');
      expect(applyUnitLabel('ફ્લેટનાં બિલ', 'gu', villa), 'વિલાનાં બિલ');
      expect(applyUnitLabel('સોસાયટી પ્રોફાઇલ', 'gu', bungalow), 'સોસાયટી પ્રોફાઇલ');
    });

    test('English', () {
      expect(applyUnitLabel('Flats & Members', 'en', bungalow), 'Bungalows & Members');
      expect(applyUnitLabel('Add a flat', 'en', bungalow), 'Add a bungalow');
      expect(applyUnitLabel('Flat / House No.:', 'en', bungalow), 'Bungalow No.:');
      expect(applyUnitLabel('Flats / Houses', 'en', rowHouse), 'Row-Houses');
      expect(applyUnitLabel('Flat-wise Income', 'en', house), 'House-wise Income');
      expect(applyUnitLabel('5 flats have not paid yet.', 'en', villa), '5 villas have not paid yet.');
      expect(applyUnitLabel('Visitors', 'en', villa), 'Visitors');
    });

    test('Hindi and Marathi', () {
      expect(applyUnitLabel('फ्लैट / मकान और सदस्य', 'hi', bungalow), 'बंगला और सदस्य');
      expect(applyUnitLabel('फ्लैट जोड़ें', 'hi', house), 'मकान जोड़ें');
      expect(applyUnitLabel('फ्लॅट / घरे व सदस्य', 'mr', bungalow), 'बंगला व सदस्य');
      expect(applyUnitLabel('फ्लॅट जोडा', 'mr', villa), 'Villa जोडा');
    });
  });
}

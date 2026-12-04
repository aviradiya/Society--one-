import 'package:flutter_test/flutter_test.dart';
import 'package:society_one/screens/office/office_widgets.dart';

void main() {
  test('rupee text to paise', () {
    expect(toPaise('1500'), 150000);
    expect(toPaise('1,500.50'), 150050);
    expect(toPaise('0'), isNull);
    expect(toPaise('abc'), isNull);
  });

  test('mobile number to +91 format', () {
    expect(toE164('9876543210'), '+919876543210');
    expect(toE164('+91 98765 43210'), '+919876543210');
    expect(toE164('919876543210'), '+919876543210');
    expect(toE164('12345'), isNull);
  });

  test('month helpers', () {
    expect(isoMonth(DateTime(2026, 1, 5)), '2026-01');
    expect(isoDay(DateTime(2026, 12, 4)), '2026-12-04');
    expect(monthLabel(DateTime(2026, 12)), 'Dec 2026');
  });
}

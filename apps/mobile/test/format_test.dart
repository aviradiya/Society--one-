import 'package:flutter_test/flutter_test.dart';
import 'package:society_one/api.dart';

void main() {
  test('formats paise as rupees', () {
    expect(rupees(150000), '₹1500');
    expect(rupees(150050), '₹1500.50');
    expect(rupees('0'), '₹0');
  });

  test('labels statuses in Gujarati', () {
    expect(statusLabels['paid'], 'ભરાઈ ગયું');
  });
}

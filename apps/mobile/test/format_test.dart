import 'package:flutter_test/flutter_test.dart';
import 'package:society_one/api.dart';

void main() {
  test('formats paise as rupees', () {
    expect(rupees(150000), '₹1,500');
    expect(rupees(150050), '₹1,500.50');
    expect(rupees(1200000), '₹12,000');
    expect(rupees(12500000), '₹1,25,000');
    expect(rupees(50000), '₹500');
    expect(rupees(-1200000), '-₹12,000');
    expect(rupees('0'), '₹0');
  });

  test('labels statuses in Gujarati', () {
    expect(statusLabels['paid'], 'Paid');
  });
}

import 'package:fifty30/core/money.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('parses rupees as text, never through floating point', () {
    expect(parseRupeesToPaise('0.1'), 10);
    expect(parseRupeesToPaise('₹ 1,23,456.7'), 12345670);
    expect(parseRupeesToPaise('500'), 50000);
    expect(parseRupeesToPaise('007.05'), 705);
    expect(parseRupeesToPaise(''), isNull);
    expect(parseRupeesToPaise('1.234'), isNull);
    expect(parseRupeesToPaise('-5'), isNull);
    expect(parseRupeesToPaise('12a'), isNull);
    expect(parseRupeesToPaise('1' * 14), isNull);
  });

  test('formats paise in Indian grouping', () {
    expect(formatPaise(12345678), '₹1,23,456.78');
    expect(formatPaise(-500), '-₹5.00');
    expect(formatPaise(0), '₹0.00');
    expect(formatPaise(100000000000), '₹1,00,00,00,000.00');
    expect(formatPaiseShort(2500000), '₹25,000');
    expect(formatPaiseShort(133250), '₹1,332.50');
  });

  test('splits like the server: floor for needs and wants, the rest saved', () {
    final split = splitBudget(10001, needsPct: 50, wantsPct: 30);
    expect(split.needs, 5000);
    expect(split.wants, 3000);
    expect(split.savings, 2001);
  });
}

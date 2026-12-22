import 'package:fifty30/core/export.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the CSV is named after the dates it covers', () {
    expect(
      csvFileName(const ExpenseFilter(from: '2026-12-01', to: '2026-12-31'), '2026-12-22'),
      'fifty30-expenses-2026-12-01-to-2026-12-31.csv',
    );
    expect(csvFileName(const ExpenseFilter(), '2026-12-22'), 'fifty30-expenses.csv');
    // An open end runs to today.
    expect(csvFileName(const ExpenseFilter(from: '2026-12-01'), '2026-12-22'),
        'fifty30-expenses-2026-12-01-to-2026-12-22.csv');
  });
}

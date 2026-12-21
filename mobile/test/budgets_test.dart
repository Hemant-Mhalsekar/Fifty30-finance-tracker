import 'package:fifty30/core/dates.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('stepping between cycles and naming them', () {
    expect(addDays('2026-12-01', -1), '2026-11-30');
    expect(addDays('2026-12-31', 1), '2027-01-01');
    expect(addDays('2028-02-28', 1), '2028-02-29');
    expect(formatRange('2026-12-01', '2026-12-31'), '1 Dec – 31 Dec 2026');
    expect(formatRange('2026-12-28', '2027-01-27'), '28 Dec 2026 – 27 Jan 2027');
    expect(shortDate('2026-12-28'), '28 Dec');
  });

  test('a past cycle in the history list', () {
    final item = CycleTotals.fromJson({
      'cycle': {
        'periodStart': '2026-11-01',
        'periodEnd': '2026-11-30',
        'salaryPaise': 10000000,
        'bonusPaise': 500000,
        'needsPaise': 5000000,
        'wantsPaise': 3000000,
        'savingsPaise': 2000000,
        'needsPct': 50,
        'wantsPct': 30,
        'savingsPct': 20,
      },
      'needsSpentPaise': 5200000,
      'wantsSpentPaise': 1000000,
      'investedPaise': 1500000,
      'savedPaise': 4300000,
      'expenseCount': 42,
    });
    expect(item.cycle.periodEnd, '2026-11-30');
    expect(item.needsSpentPaise > item.cycle.needsPaise, isTrue);
    expect(item.savedPaise, 4300000);
  });

  test('the report carries spending per category', () {
    final spend = CategorySpend.fromJson({
      'categoryId': 'c1',
      'name': 'Groceries',
      'archived': false,
      'type': 'NEED',
      'spentPaise': 845000,
      'expenseCount': 9,
    });
    expect(spend.type, BudgetType.need);
    expect(spend.spentPaise, 845000);
    expect(spend.expenseCount, 9);
  });
}

import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('the filter becomes the API query; empty parts are left out', () {
    expect(const ExpenseFilter().toQuery(), '');
    const filter = ExpenseFilter(from: '2026-12-01', to: '2026-12-31', categoryId: 'c 1', type: BudgetType.want, query: ' chai & biscuits ');
    expect(filter.toQuery(), 'from=2026-12-01&to=2026-12-31&categoryId=c+1&type=WANT&q=chai+%26+biscuits');
    // copyWith can clear a field (all time, all types) as well as set it.
    final cleared = filter.copyWith(from: () => null, to: () => null, type: () => null);
    expect(cleared.toQuery(), 'categoryId=c+1&q=chai+%26+biscuits');
  });

  test('a page carries the total of every match and the day totals', () {
    final page = ExpensePage.fromJson({
      'items': [
        {'id': 'e1', 'categoryId': 'c1', 'type': 'WANT', 'amountPaise': 2000, 'expenseDate': '2026-12-14', 'description': 'Chai'},
      ],
      'page': 0,
      'size': 20,
      'totalItems': 31,
      'totalPages': 2,
      'totalPaise': 1234500,
      'dayTotals': [
        {'date': '2026-12-14', 'totalPaise': 52000},
      ],
    });
    expect(page.totalPaise, 1234500);
    expect(page.dayTotals, {'2026-12-14': 52000});
    expect(page.items.single.type, BudgetType.want);
  });
}

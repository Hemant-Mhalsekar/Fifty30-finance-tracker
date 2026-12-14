import 'package:fifty30/core/quick_repeats.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

const dining = Category(id: 'c1', name: 'Dining', type: BudgetType.want, archived: false);
const other = Category(id: 'c2', name: 'Other', type: null, archived: false);
const old = Category(id: 'c3', name: 'Old', type: BudgetType.need, archived: true);

Expense e(String id, String description, String categoryId, int paise, {BudgetType type = BudgetType.want}) =>
    Expense(id: id, categoryId: categoryId, type: type, amountPaise: paise, expenseDate: '2026-12-14', description: description);

void main() {
  test('repeats seen twice, most often first, archived categories left out', () {
    final recent = [
      e('1', 'Chai', 'c1', 2000),
      e('2', 'Gift', 'c2', 50000, type: BudgetType.need),
      e('3', ' chai ', 'c1', 2000),
      e('4', 'Lunch', 'c1', 15000),
      e('5', 'Gift', 'c2', 50000, type: BudgetType.need),
      e('6', 'Chai', 'c1', 2000),
      e('7', 'Rent', 'c3', 100),
      e('8', 'Rent', 'c3', 100),
    ];
    final repeats = quickRepeats(recent, [dining, other, old]);
    expect(repeats.map((r) => r.description), ['Chai', 'Gift']);
    // Other keeps the type it was logged with; typed categories send none.
    expect(repeats[0].type, isNull);
    expect(repeats[1].type, BudgetType.need);
    expect(repeats[1].expenseOn('2026-12-15').toJson(),
        {'amountPaise': 50000, 'categoryId': 'c2', 'description': 'Gift', 'expenseDate': '2026-12-15', 'type': 'NEED'});
  });

  test('category chips: recently used first, then by name, archived left out', () {
    final ordered = orderByRecentUse([other, dining, old], [e('1', 'Chai', 'c1', 2000)]);
    expect(ordered.map((c) => c.name), ['Dining', 'Other']);
  });
}

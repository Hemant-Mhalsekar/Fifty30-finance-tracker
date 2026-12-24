import 'package:fifty30/core/streak.dart';
import 'package:fifty30/core/subscriptions.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

// The same cases as the website's streak.test.ts and subscriptions.test.ts.

WeeklyData data(String from, List<(String, BudgetType, int)> daily) => WeeklyData(
      from: from,
      to: '2026-12-24',
      cycles: const [],
      daily: [for (final (date, type, spent) in daily) DailySpend(date: date, type: type, spentPaise: spent)],
    );

RecurringExpense item(String id, String categoryId, int amount, Frequency frequency,
        {BudgetType? type, bool paused = false}) =>
    RecurringExpense(
      id: id,
      categoryId: categoryId,
      amountPaise: amount,
      description: id,
      nextDueDate: '2027-01-05',
      paused: paused,
      due: false,
      type: type,
      schedule: Schedule(frequency: frequency, dayOfMonth: 5),
    );

void main() {
  group('noSpendStreak', () {
    test('is null before anything is logged', () {
      expect(noSpendStreak(data('2026-11-02', []), '2026-12-24'), isNull);
    });

    test('counts wants-free days up to today; needs and investments do not break it', () {
      final s = noSpendStreak(
        data('2026-11-02', [
          ('2026-12-01', BudgetType.need, 1000),
          ('2026-12-20', BudgetType.want, 500),
          ('2026-12-22', BudgetType.need, 40000),
          ('2026-12-23', BudgetType.investment, 500000),
        ]),
        '2026-12-24',
      )!;
      expect(s.days, 4);
      expect(s.atLeast, isFalse);
      expect(s.brokenToday, isFalse);
      expect([for (final d in s.week) d.state], [
        DayState.clear, DayState.clear, DayState.clear, DayState.clear, //
        DayState.future, DayState.future, DayState.future,
      ]);
      expect(s.week.first.date, '2026-12-21');
      expect(s.clearThisWeek, 4);
    });

    test('a want today ends the run', () {
      final s = noSpendStreak(data('2026-11-02', [('2026-12-24', BudgetType.want, 100)]), '2026-12-24')!;
      expect(s.days, 0);
      expect(s.brokenToday, isTrue);
      expect(s.week[3].state, DayState.spent);
    });

    test('stops at the first logged day, and days before it are unknown', () {
      final s = noSpendStreak(data('2026-11-02', [('2026-12-23', BudgetType.need, 100)]), '2026-12-24')!;
      expect(s.days, 2);
      expect([for (final d in s.week.take(4)) d.state],
          [DayState.before, DayState.before, DayState.clear, DayState.clear]);
    });

    test('says "at least" when the run reaches back past the data', () {
      final s = noSpendStreak(data('2026-11-02', [('2026-11-02', BudgetType.need, 100)]), '2026-12-24')!;
      expect(s.days, 53);
      expect(s.atLeast, isTrue);
    });
  });

  test('subscriptions: wants only, per year, costliest first, paused ones not counted', () {
    const cats = [
      Category(id: 'fun', name: 'Entertainment', type: BudgetType.want, archived: false),
      Category(id: 'rent', name: 'Rent', type: BudgetType.need, archived: false),
      Category(id: 'other', name: 'Other', type: null, archived: false),
    ];
    final s = subscriptions([
      item('Netflix', 'fun', 64900, Frequency.monthly),
      item('Rent', 'rent', 1500000, Frequency.monthly),
      item('Prime', 'fun', 149900, Frequency.yearly),
      item('Cricket club', 'other', 20000, Frequency.weekly, type: BudgetType.want),
      item('Gym', 'fun', 150000, Frequency.monthly, paused: true),
      item('Insurance', 'other', 500000, Frequency.yearly, type: BudgetType.need),
    ], cats);
    expect([for (final x in s.active) x.item.description], ['Cricket club', 'Netflix', 'Prime']);
    expect([for (final x in s.active) x.yearlyPaise], [1040000, 778800, 149900]);
    expect([for (final x in s.paused) x.item.description], ['Gym']);
    expect(s.yearlyPaise, 1968700);
    expect(s.monthlyPaise, 164100);
  });

  test('subscriptions: filters, search, sort, coming up and by category', () {
    const cats = [
      Category(id: 'fun', name: 'Entertainment', type: BudgetType.want, archived: false),
      Category(id: 'fit', name: 'Fitness', type: BudgetType.want, archived: false),
    ];
    RecurringExpense at(String id, String cat, int amount, Frequency f, String next, {bool paused = false}) =>
        RecurringExpense(
          id: id,
          categoryId: cat,
          amountPaise: amount,
          description: id,
          nextDueDate: next,
          paused: paused,
          due: false,
          schedule: Schedule(frequency: f, dayOfMonth: 5),
        );
    final data = subscriptions([
      at('Netflix', 'fun', 64900, Frequency.monthly, '2027-01-05'),
      at('Prime', 'fun', 149900, Frequency.yearly, '2027-03-01'),
      at('Yoga', 'fit', 30000, Frequency.weekly, '2026-12-27'),
      at('Gym', 'fit', 150000, Frequency.monthly, '2027-01-01', paused: true),
    ], cats);
    List<String> names(List<Subscription> rows) => [for (final r in rows) r.item.description];
    expect(names(shownSubscriptions(data, SubsFilter.all, SubsSort.cost, '')), ['Yoga', 'Netflix', 'Prime', 'Gym']);
    expect(names(shownSubscriptions(data, SubsFilter.monthly, SubsSort.cost, '')), ['Netflix']);
    expect(names(shownSubscriptions(data, SubsFilter.paused, SubsSort.cost, '')), ['Gym']);
    expect(names(shownSubscriptions(data, SubsFilter.all, SubsSort.name, 'fit')), ['Yoga', 'Gym']);
    expect(filterCounts(data)[SubsFilter.weekly], 1);
    expect(names(comingUp(data, '2026-12-25', '2027-01-24')), ['Yoga', 'Netflix']);
    expect([for (final g in byCategory(data)) (g.name, g.yearlyPaise, g.count)],
        [('Fitness', 1560000, 1), ('Entertainment', 928700, 2)]);
  });
}

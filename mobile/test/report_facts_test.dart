import 'package:fifty30/core/budget.dart';
import 'package:fifty30/core/report_facts.dart';
import 'package:fifty30/core/reports.dart';
import 'package:fifty30/data/models.dart';
import 'package:fifty30/widgets/spend_trend.dart';
import 'package:flutter_test/flutter_test.dart';

// The same cases as the website's reportFacts.test.ts, so the two stay in step.

CategorySpend cat(String name, BudgetType type, int spent, int count) => CategorySpend(
      categoryId: name.toLowerCase(),
      name: name,
      archived: false,
      type: type,
      spentPaise: spent,
      expenseCount: count,
    );

CycleReport report(int elapsed, int total, int needs, int wants, List<CategorySpend> categories) => CycleReport(
      cycle: const Cycle(
        periodStart: '2026-12-01',
        periodEnd: '2026-12-31',
        salaryPaise: 2500000,
        bonusPaise: 0,
        needsPaise: 1500000,
        wantsPaise: 500000,
        savingsPaise: 500000,
        needsPct: 60,
        wantsPct: 20,
        savingsPct: 20,
        salaryConfirmed: true,
      ),
      daysTotal: total,
      daysElapsed: elapsed,
      daysRemaining: total - elapsed,
      needs: BudgetLine(allocatedPaise: 1500000, spentPaise: needs, remainingPaise: 1500000 - needs, overspent: false),
      wants: BudgetLine(
          allocatedPaise: 500000, spentPaise: wants, remainingPaise: 500000 - wants, overspent: wants > 500000),
      plannedSavingsPaise: 500000,
      savedPaise: 2500000 - needs - wants,
      investedPaise: 0,
      expenseCount: 0,
      categories: categories,
    );

Expense expense(String id, int amount, BudgetType type) =>
    Expense(id: id, categoryId: 'c', type: type, amountPaise: amount, expenseDate: '2026-12-01', description: id);

WeeklyData weekly(String to, List<DailySpend> daily) =>
    WeeklyData(from: '2026-11-02', to: to, cycles: const [], daily: daily);

void main() {
  test('projection scales spending so far to the whole cycle, to the nearest ₹100', () {
    final p = projection(report(10, 30, 100000, 200000, []));
    expect(p.projectedPaise, 900000);
    expect(p.projectedSavedPaise, 1600000);
    expect(projection(report(2, 30, 100000, 0, [])).projectedPaise, isNull);
  });

  test('a big one-off payment like rent counts once', () {
    final rent = expense('rent', 1200000, BudgetType.need);
    expect(projection(report(11, 31, 1250000, 60000, []), [rent]).projectedPaise, 1510000);
  });

  test('weeks: Monday, this week against the same days last week, and weekday averages', () {
    expect(mondayOf('2026-12-23'), '2026-12-21');
    expect(mondayOf('2026-12-27'), '2026-12-21');
    final w = weekComparison(weekly('2026-12-23', const [
      DailySpend(date: '2026-12-15', type: BudgetType.want, spentPaise: 100000),
      DailySpend(date: '2026-12-19', type: BudgetType.want, spentPaise: 900000),
      DailySpend(date: '2026-12-22', type: BudgetType.need, spentPaise: 150000),
      DailySpend(date: '2026-12-22', type: BudgetType.investment, spentPaise: 500000),
    ]))!;
    expect([w.thisWeekPaise, w.sameDaysLastWeekPaise, w.lastWeekPaise, w.pct], [150000, 100000, 1000000, 50]);
    expect(
        weekComparison(weekly('2026-12-23', const [DailySpend(date: '2026-12-21', type: BudgetType.want, spentPaise: 1)])),
        isNull);
    final data = weekly('2026-12-27', const [
      DailySpend(date: '2026-12-21', type: BudgetType.want, spentPaise: 10000),
      DailySpend(date: '2026-12-26', type: BudgetType.want, spentPaise: 50000),
    ]);
    final rows = byWeekday(data);
    expect([rows[0].day, rows[0].totalPaise, rows[0].count], ['Mon', 10000, 1]);
    expect([rows[5].day, rows[5].averagePaise], ['Sat', 50000]);
    expect(daysCovered(data), 7);
  });

  test('saving chances: wants heading over plan, wants bought often, recurring wants', () {
    final r = report(10, 30, 0, 300000, [cat('Dining', BudgetType.want, 132000, 8), cat('Rent', BudgetType.need, 0, 0)]);
    final recurring = [
      const RecurringExpense(
          id: '1', categoryId: 'x', type: BudgetType.want, amountPaise: 19900, description: 'Netflix',
          nextDueDate: '2027-01-01', paused: false, due: false),
      const RecurringExpense(
          id: '2', categoryId: 'x', type: BudgetType.want, amountPaise: 120000, description: 'Prime',
          nextDueDate: '2027-01-01', paused: false, due: false,
          schedule: Schedule(frequency: Frequency.yearly, dayOfMonth: 1, monthOfYear: 1)),
    ];
    final chances = savingChances(r, recurring);
    expect(chances.map((c) => c.key), ['wants-pace', 'often-dining', 'recurring-wants']);
    expect(chances[0].detail, contains('₹9,000'));
    expect(chances[1].title, 'Dining: 8 times this cycle');
    expect(chances[1].savesPaise, 66000);
    expect(chances[2].title, '2 recurring wants: ₹299 a cycle');
  });

  test('highlights lead with the biggest category and the pace', () {
    final r = report(23, 31, 25000, 191900,
        [cat('Dining', BudgetType.want, 132000, 8), cat('Groceries', BudgetType.need, 25000, 1)]);
    final lines = highlightLines(r, null, byWeekday(weekly('2026-12-23', const [])), 0);
    expect(lines[0], 'Dining is 84% of your spending: ₹1,320 across 8 expenses.');
    expect(lines[1], "At this pace you'll spend about ₹2,900 this cycle, within your ₹20,000 plan.");
  });

  test('top expenses keep the biggest needs and wants', () {
    final top = topExpenses([
      expense('a', 100, BudgetType.want),
      expense('b', 900, BudgetType.investment),
      expense('c', 500, BudgetType.need),
    ]);
    expect(top.map((e) => e.id), ['c', 'a']);
  });

  test('the trend keeps a running total and starts the even pace with big one-off payments', () {
    final r = CycleReport(
      cycle: report(1, 31, 0, 0, []).cycle,
      daysTotal: 31,
      daysElapsed: 3,
      daysRemaining: 28,
      needs: const BudgetLine(allocatedPaise: 1500000, spentPaise: 1200000, remainingPaise: 300000, overspent: false),
      wants: const BudgetLine(allocatedPaise: 500000, spentPaise: 10000, remainingPaise: 490000, overspent: false),
      plannedSavingsPaise: 500000,
      savedPaise: 0,
      investedPaise: 0,
      expenseCount: 2,
      daily: const [
        DailySpend(date: '2026-12-01', type: BudgetType.need, spentPaise: 1200000),
        DailySpend(date: '2026-12-03', type: BudgetType.want, spentPaise: 10000),
        DailySpend(date: '2026-12-03', type: BudgetType.investment, spentPaise: 99999),
      ],
    );
    final days = trendDays(r, '2026-12-03', upFrontPaise: 1200000);
    expect(days.map((d) => d.runningPaise), [1200000, 1200000, 1210000]);
    // ₹12,000 up front, then ₹8,000 spread over 31 days: about ₹258 a day.
    expect(days.map((d) => d.pacePaise), [1225800, 1251600, 1277400]);
  });

  test('the Cycles view: what changed most, and heatmap shades', () {
    CategoryTrend trend(String name, List<int> perCycle) => CategoryTrend(
        key: name, categoryId: name, splitByType: false, name: name, type: BudgetType.want, archived: false,
        perCycle: perCycle);
    final changes = categoryChanges([
      trend('Dining', [100000, 250000]),
      trend('Rent', [2200000, 2200000]),
      trend('Shopping', [400000, 150000]),
      trend('Health', [0, 65000]),
    ], 1, 0);
    expect(changes.map((c) => [c.name, c.diffPaise, c.pct]), [
      ['Shopping', -250000, -62],
      ['Dining', 150000, 150],
      ['Health', 65000, null],
    ]);
    expect([0, 1, 25, 26, 50, 100].map((v) => heatLevel(v, 100)), [0, 1, 1, 2, 2, 4]);
  });

  test('only needs and wants start the weeks, not an investment', () {
    final data = weekly('2026-12-23', const [
      DailySpend(date: '2026-12-15', type: BudgetType.investment, spentPaise: 50000),
      DailySpend(date: '2026-12-22', type: BudgetType.want, spentPaise: 10000),
    ]);
    expect(firstLogged(data), '2026-12-22');
    expect(weekComparison(data), isNull);
  });

  test('paymentBreakdown: needs and wants by method, biggest first, not set last; empty when none says', () {
    Expense paid(String id, int amount, BudgetType type, PaymentMethod? m) => Expense(
        id: id,
        categoryId: 'c',
        type: type,
        amountPaise: amount,
        expenseDate: '2026-12-01',
        description: id,
        paymentMethod: m);
    expect(paymentBreakdown([expense('a', 1000, BudgetType.need)]), isEmpty);
    final rows = paymentBreakdown([
      paid('a', 30000, BudgetType.need, PaymentMethod.upi),
      paid('b', 10000, BudgetType.want, PaymentMethod.card),
      paid('c', 20000, BudgetType.want, PaymentMethod.upi),
      paid('d', 50000, BudgetType.need, null),
      paid('e', 99999, BudgetType.investment, PaymentMethod.bank),
    ]);
    expect([for (final r in rows) r.method], [PaymentMethod.upi, PaymentMethod.card, null]);
    expect([for (final r in rows) r.totalPaise], [50000, 10000, 50000]);
    expect([for (final r in rows) r.count], [2, 1, 1]);
    expect([for (final r in rows) r.sharePct], [45, 9, 45]);
  });

  test('categoryAlerts: Other adds up across types, at 80% or more, the fullest first', () {
    final r = report(10, 31, 0, 0, [
      cat('Dining', BudgetType.want, 250000, 5),
      const CategorySpend(
          categoryId: 'other', name: 'Other', archived: false, type: BudgetType.need, spentPaise: 30000, expenseCount: 1),
      const CategorySpend(
          categoryId: 'other', name: 'Other', archived: false, type: BudgetType.want, spentPaise: 80000, expenseCount: 2),
      cat('Fuel', BudgetType.need, 100000, 2),
    ]);
    const cats = [
      Category(id: 'dining', name: 'Dining', type: BudgetType.want, archived: false, limitPaise: 300000),
      Category(id: 'other', name: 'Other', type: null, archived: false, limitPaise: 100000),
      Category(id: 'fuel', name: 'Fuel', type: BudgetType.need, archived: false, limitPaise: 500000),
      Category(id: 'gym', name: 'Gym', type: BudgetType.want, archived: false),
    ];
    expect(categorySpent(r, 'other'), 110000);
    final alerts = categoryAlerts(r, cats);
    expect([for (final a in alerts) (a.category.name, a.level, a.percent, a.over)], [
      ('Other', AlertLevel.reached, 110, true),
      ('Dining', AlertLevel.near, 83, false),
    ]);
    expect(categoryAlertText(alerts[1], 1), 'Dining: 83% of its ₹3,000 limit used, with 1 day to go.');
  });
}

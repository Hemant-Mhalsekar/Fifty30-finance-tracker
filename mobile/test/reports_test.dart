import 'package:fifty30/core/money.dart';
import 'package:fifty30/core/reports.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

Cycle cycle(String start, String end, {int salary = 10000000, int bonus = 0}) => Cycle(
      periodStart: start,
      periodEnd: end,
      salaryPaise: salary,
      bonusPaise: bonus,
      needsPaise: salary * 50 ~/ 100,
      wantsPaise: salary * 30 ~/ 100,
      savingsPaise: salary - salary * 80 ~/ 100,
      needsPct: 50,
      wantsPct: 30,
      savingsPct: 20,
      salaryConfirmed: true,
    );

CycleTotals totals(Cycle c, {int needs = 0, int wants = 0, int invested = 0, int count = 1}) => CycleTotals(
      cycle: c,
      needsSpentPaise: needs,
      wantsSpentPaise: wants,
      investedPaise: invested,
      savedPaise: c.salaryPaise + c.bonusPaise - needs - wants,
      expenseCount: count,
    );

void main() {
  test('rounding and labels match the website', () {
    expect(jsRound(2.5), 3);
    expect(jsRound(-2.5), -2);
    expect(cycleMonth('2026-10-30', '2026-11-29'), 'Nov 2026');
    // From ₹10k up, whole thousands, as on the website (12.5 rounds up).
    expect(formatPaiseCompact(1250000), '₹13k');
    expect(formatPaiseCompact(450000), '₹4.5k');
    expect(formatPaiseCompact(4500000), '₹45k');
    expect(formatPaiseCompact(15000000), '₹1.5L');
    expect(formatPaiseCompact(-90000), '−₹900');
    expect(changePct(120, 100), 20);
    expect(changePct(5, 0), isNull);
  });

  test('savings count only finished cycles with expenses', () {
    final items = [
      totals(cycle('2026-09-01', '2026-09-30'), needs: 5000000, wants: 2000000),
      totals(cycle('2026-10-01', '2026-10-31'), count: 0),
      totals(cycle('2026-11-01', '2026-11-30'), needs: 6000000, wants: 5000000, invested: 1000000),
      totals(cycle('2026-12-01', '2026-12-31'), needs: 1000000),
    ];
    final s = savingsSummary(items, '2026-12-21', openingPaise: 100000);
    expect(s.rows.length, 2);
    expect(s.skipped, 1);
    expect(s.totalSavedPaise, 3000000 - 1000000);
    expect(s.rows.last.runningPaise, 100000 + 2000000);
    expect(s.totalInvestedPaise, 1000000);
    expect(s.current?.cycle.periodStart, '2026-12-01');
    expect(cycleInsights(items, '2026-12-21'), ['Nov 2026 ended with a deficit of 10% of your income.']);
  });

  test('weeks get a plan prorated from their cycle', () {
    final data = WeeklyData(
      from: '2026-11-30',
      to: '2026-12-09',
      cycles: [cycle('2026-12-01', '2026-12-31', salary: 3100000)],
      daily: const [
        DailySpend(date: '2026-12-02', type: BudgetType.need, spentPaise: 50000),
        DailySpend(date: '2026-12-08', type: BudgetType.want, spentPaise: 20000),
        DailySpend(date: '2026-12-08', type: BudgetType.investment, spentPaise: 99900),
      ],
    );
    final rows = weekRows(data);
    expect(rows.length, 2);
    // 80% of 31,000 over 31 days is 800 a day; the first week has 6 days in the cycle.
    expect(rows.first.planPaise, 480000);
    expect(rows.first.needsPaise, 50000);
    expect(rows.last.current, isTrue);
    expect(rows.last.wantsPaise, 20000);
    expect(rows.last.investedPaise, 99900);
  });

  test('"Other" logged as both a need and a want becomes two lines', () {
    final data = CategoryTrendsData(
      cycles: [cycle('2026-11-01', '2026-11-30'), cycle('2026-12-01', '2026-12-31')],
      rows: const [
        CycleCategorySpend(periodStart: '2026-11-01', categoryId: 'o', name: 'Other', archived: false, type: BudgetType.need, spentPaise: 100000),
        CycleCategorySpend(periodStart: '2026-11-01', categoryId: 'o', name: 'Other', archived: false, type: BudgetType.want, spentPaise: 200000),
        CycleCategorySpend(periodStart: '2026-12-01', categoryId: 'g', name: 'Groceries', archived: false, type: BudgetType.need, spentPaise: 900000),
        CycleCategorySpend(periodStart: '2026-12-01', categoryId: 's', name: 'SIP', archived: false, type: BudgetType.investment, spentPaise: 500000),
      ],
    );
    final s = categoryTrends(data, '2026-12-21');
    expect(s.currentIndex, 1);
    expect(s.lastIndex, 0);
    expect(s.beforeIndex, -1);
    expect([for (final c in s.categories) c.name], ['Groceries', 'Other (wants)', 'Other (needs)']);
    expect(categoryInsights(s).first, 'Other (wants) was your biggest spend in Nov 2026: ₹2,000, 67% of needs and wants.');
    expect(
      categoryExpensesPath(categoryId: 'o', type: BudgetType.want, splitByType: true, from: '2026-11-01', to: '2026-11-30'),
      '/expenses?categoryId=o&from=2026-11-01&to=2026-11-30&type=WANT',
    );
  });

  test('year in review', () {
    final items = [
      totals(cycle('2026-01-01', '2026-01-31'), needs: 5000000, wants: 2000000),
      totals(cycle('2026-02-01', '2026-02-28'), needs: 4000000, wants: 4000000),
      totals(cycle('2026-12-01', '2026-12-31'), needs: 100000),
    ];
    final review = yearReview(items, const [], 2026, '2026-12-21')!;
    expect(review.cycles, 3);
    expect(review.complete, isFalse);
    expect(review.savedCycles, 2);
    expect(review.savingsRatePct, 25);
    expect(review.best?.month, 'Jan 2026');
    expect(review.worst?.month, 'Feb 2026');
    expect(review.wantsOverCycles, 1);
    expect(yearReviewLines(review).first, 'You saved ₹50,000 in 2026 so far, 25% of your income over 2 finished cycles.');
    expect(reviewYears(items, '2026-12-21').initial, 2026);
  });
}

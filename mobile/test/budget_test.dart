import 'package:fifty30/core/budget.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

CycleReport report({
  required int needsSpent,
  required int wantsSpent,
  int needsPlan = 2500000,
  int wantsPlan = 1500000,
  int elapsed = 10,
  int total = 30,
  int remaining = 20,
}) {
  BudgetLine line(int plan, int spent) =>
      BudgetLine(allocatedPaise: plan, spentPaise: spent, remainingPaise: plan - spent, overspent: spent > plan);
  return CycleReport(
    cycle: const Cycle(
      periodStart: '2026-12-01',
      periodEnd: '2026-12-30',
      salaryPaise: 5000000,
      bonusPaise: 0,
      needsPaise: 2500000,
      wantsPaise: 1500000,
      savingsPaise: 1000000,
      needsPct: 50,
      wantsPct: 30,
      savingsPct: 20,
      salaryConfirmed: true,
    ),
    daysTotal: total,
    daysElapsed: elapsed,
    daysRemaining: remaining,
    needs: line(needsPlan, needsSpent),
    wants: line(wantsPlan, wantsSpent),
    plannedSavingsPaise: 1000000,
    savedPaise: 5000000 - needsSpent - wantsSpent,
    investedPaise: 0,
    expenseCount: 1,
  );
}

void main() {
  test('daily allowance counts today and rounds down to whole rupees', () {
    // ₹40,000 - ₹10,000 spent = ₹30,000 over 21 days (today included) = ₹1,428.57 -> ₹1,428.
    expect(dailyAllowancePaise(report(needsSpent: 600000, wantsSpent: 400000)), 142800);
    expect(dailyAllowancePaise(report(needsSpent: 3000000, wantsSpent: 1500000)), 0);
  });

  test('pace: over plan, ahead of an even pace by more than 5%, or on track', () {
    expect(paceStatus(report(needsSpent: 2600000, wantsSpent: 0)).label, 'Over plan');
    // A third of the cycle gone: even pace is ₹13,333; ₹14,500 is more than 5% ahead.
    expect(paceStatus(report(needsSpent: 1000000, wantsSpent: 450000)).label, 'Ahead of pace');
    expect(paceStatus(report(needsSpent: 1000000, wantsSpent: 300000)).label, 'On track');
  });

  test('budget alerts at exactly 80% and at 100%', () {
    expect(alertLevel(79999, 100000), isNull);
    expect(alertLevel(80000, 100000), AlertLevel.near);
    expect(alertLevel(100000, 100000), AlertLevel.reached);
    expect(alertLevel(0, 0), isNull);
  });
}

import 'package:fifty30/core/goal_planning.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

// The same cases as the website's goalPlanning.test.ts.

Goal goal(String id,
        {GoalPriority priority = GoalPriority.medium,
        String targetDate = '2027-12-31',
        int remaining = 1000000,
        int perCycle = 100000,
        int percent = 0,
        GoalStatus status = GoalStatus.active,
        int? planned}) =>
    Goal(
      id: id,
      name: id,
      targetPaise: 1000000,
      savedPaise: 0,
      targetDate: targetDate,
      remainingPaise: remaining,
      cyclesLeft: 10,
      perCyclePaise: perCycle,
      percent: percent,
      status: status,
      priority: priority,
      plannedPaise: planned,
    );

void main() {
  final goals = [
    goal('Car', priority: GoalPriority.low, targetDate: '2028-06-30', remaining: 5000000),
    goal('Phone', priority: GoalPriority.high, targetDate: '2027-09-30', percent: 80, remaining: 200000),
    goal('Trip', targetDate: '2027-03-31'),
    goal('Laptop', status: GoalStatus.done, percent: 100, remaining: 0, perCycle: 0),
    goal('Gym', status: GoalStatus.dropped, perCycle: 0),
  ];
  List<String> names(List<Goal> gs) => [for (final g in gs) g.name];

  test('filters and sorting', () {
    expect(names(shownGoals(goals, GoalFilter.all, GoalSort.plan)), ['Phone', 'Trip', 'Car', 'Laptop']);
    expect(names(shownGoals(goals, GoalFilter.active, GoalSort.date)), ['Trip', 'Phone', 'Car']);
    expect(names(shownGoals(goals, GoalFilter.active, GoalSort.left)), ['Phone', 'Trip', 'Car']);
    expect(names(shownGoals(goals, GoalFilter.almost, GoalSort.plan)), ['Phone']);
    expect(names(shownGoals(goals, GoalFilter.completed, GoalSort.plan)), ['Laptop']);
    expect(names(shownGoals(goals, GoalFilter.dropped, GoalSort.plan)), ['Gym']);
    expect(goalCounts(goals)[GoalFilter.all], 4);
    expect(names(shownGoals(goals, GoalFilter.active, GoalSort.plan, PriorityFilter.low)), ['Car']);
    expect(goalCounts(goals, PriorityFilter.high)[GoalFilter.all], 1);
  });

  test('dates and pay cycles', () {
    expect(addMonths('2027-01-31', 1), '2027-02-28');
    expect(finishDate('2027-01-14', 4), '2027-04-14');
    expect(monthLabel('2027-04-14'), 'Apr 2027');
    expect(cycleEndFor('2027-01-14', '2027-08-15'), '2027-09-14');
    expect(cyclesLate('2027-01-14', '2027-08-15', '2027-10-14'), 1);
    expect(cyclesToFinish(1000000, 0), isNull);
  });

  test('allocation and what-if', () {
    expect(allocate(goals, 150000), {'Phone': 100000, 'Trip': 50000, 'Car': 0});
    final w = whatIf(goal('Bike', remaining: 1200000), 50000, '2027-01-14')!;
    expect((w.cycles, w.finish, w.monthsSooner), (8, '2027-08-14', 4));
  });

  test('templates and progress', () {
    const o = GoalsOverview(
        goals: [],
        perCyclePaise: 0,
        plannedSavingsPaise: 1000000,
        averageSavedPaise: null,
        incomePaise: 5000000,
        wantsPlanPaise: 1500000);
    final fund = goalTemplates(o, '2026-12-25').first;
    expect((fund.targetPaise, fund.targetDate, fund.horizon), (7500000, '2028-03-25', GoalHorizon.long));
    expect(
      [
        for (final p in progressPoints(const [
          GoalContribution(amountPaise: -1000, kind: 'WITHDRAW', createdAt: '2027-01-03T10:00:00Z'),
          GoalContribution(amountPaise: 5000, kind: 'ADD', createdAt: '2027-01-02T10:00:00Z'),
          GoalContribution(amountPaise: 2000, kind: 'START', createdAt: '2027-01-01T10:00:00Z'),
        ]))
          p.savedPaise,
      ],
      [2000, 7000, 6000],
    );
  });
}

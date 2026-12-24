import '../data/models.dart';

// The app's copy of the website's goalPlanning.ts: filters, the planner's sliders and dates,
// "what if", the pay-day split preview, the leftover sweep, templates and the progress line.
// Keep the two in step.

enum GoalFilter { all, active, almost, completed, dropped }

/// The priority picker, on top of the filter: any, or one priority.
enum PriorityFilter { any, high, medium, low }

bool _hasPriority(Goal g, PriorityFilter p) => switch (p) {
      PriorityFilter.any => true,
      PriorityFilter.high => g.priority == GoalPriority.high,
      PriorityFilter.medium => g.priority == GoalPriority.medium,
      PriorityFilter.low => g.priority == GoalPriority.low,
    };

enum GoalSort { plan, left, date }

/// "Almost there" from this share saved.
const almostPercent = 75;

const _rank = {GoalPriority.high: 0, GoalPriority.medium: 1, GoalPriority.low: 2};

bool _matches(Goal g, GoalFilter f) => switch (f) {
      GoalFilter.all => g.status != GoalStatus.dropped,
      GoalFilter.active => g.open,
      GoalFilter.almost => g.open && g.percent >= almostPercent,
      GoalFilter.completed => g.status == GoalStatus.done,
      GoalFilter.dropped => g.status == GoalStatus.dropped,
    };

/// The plan's order: higher priority first, then the sooner date.
int planOrder(Goal a, Goal b) {
  final rank = _rank[a.priority]! - _rank[b.priority]!;
  return rank != 0 ? rank : a.targetDate.compareTo(b.targetDate);
}

/// The goals a filter keeps, sorted; open goals always before reached, bought and dropped ones.
List<Goal> shownGoals(List<Goal> goals, GoalFilter filter, GoalSort sort,
    [PriorityFilter priority = PriorityFilter.any]) {
  int by(Goal a, Goal b) => switch (sort) {
        GoalSort.plan => planOrder(a, b),
        GoalSort.left => a.remainingPaise != b.remainingPaise ? a.remainingPaise - b.remainingPaise : planOrder(a, b),
        GoalSort.date => a.targetDate != b.targetDate ? a.targetDate.compareTo(b.targetDate) : planOrder(a, b),
      };
  return [for (final g in goals) if (_matches(g, filter) && _hasPriority(g, priority)) g]..sort((a, b) {
      final open = (b.open ? 1 : 0) - (a.open ? 1 : 0);
      return open != 0 ? open : by(a, b);
    });
}

/// How many goals each filter chip would show, within the picked priority.
Map<GoalFilter, int> goalCounts(List<Goal> goals, [PriorityFilter priority = PriorityFilter.any]) => {
      for (final f in GoalFilter.values) f: goals.where((g) => _matches(g, f) && _hasPriority(g, priority)).length
    };

// ---- dates by pay cycle, month by month like the server's ----

/// The same day [months] later, or the month's last day when it's shorter: 31 Jan + 1 -> 28 Feb.
String addMonths(String iso, int months) {
  final p = iso.split('-').map(int.parse).toList();
  final last = DateTime.utc(p[0], p[1] + months + 1, 0).day;
  final d = DateTime.utc(p[0], p[1] + months, p[2] < last ? p[2] : last);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// Months between two dates' months: Aug 2027 vs Mar 2027 = 5.
int monthsBetween(String from, String to) {
  final a = from.split('-').map(int.parse).toList();
  final b = to.split('-').map(int.parse).toList();
  return (b[0] - a[0]) * 12 + (b[1] - a[1]);
}

/// Pay cycles to save [remaining] at [perCycle] a cycle; null when it would never get there.
int? cyclesToFinish(int remaining, int perCycle) {
  if (remaining <= 0) return 0;
  if (perCycle <= 0) return null;
  return (remaining + perCycle - 1) ~/ perCycle;
}

/// The end of the n-th pay cycle from the current one (1 = this one).
String finishDate(String cycleEnd, int cycles) => addMonths(cycleEnd, cycles > 1 ? cycles - 1 : 0);

/// The end of the pay cycle a date falls in: the first cycle end on or after it.
String cycleEndFor(String cycleEnd, String iso) {
  var months = monthsBetween(cycleEnd, iso) - 1;
  if (months < 0) months = 0;
  while (addMonths(cycleEnd, months).compareTo(iso) < 0) {
    months++;
  }
  return addMonths(cycleEnd, months);
}

/// Whole pay cycles a finish is after the cycle of the chosen date (negative: early, 0: on time).
int cyclesLate(String cycleEnd, String targetDate, String finish) =>
    monthsBetween(cycleEndFor(cycleEnd, targetDate), finish);

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Mar 2027" for a plan's finish, where the exact day doesn't matter.
String monthLabel(String iso) {
  final p = iso.split('-').map(int.parse).toList();
  return '${_months[p[1] - 1]} ${p[0]}';
}

// ---- the planner ----

/// The savings available, shared across open goals in plan order, each up to what it needs this
/// cycle: the planner's "Fit my savings plan" and pay day's split.
Map<String, int> allocate(List<Goal> goals, int budget) {
  final shares = <String, int>{};
  var left = budget < 0 ? 0 : budget;
  for (final g in [for (final g in goals) if (g.open) g]..sort(planOrder)) {
    var share = g.perCyclePaise < g.remainingPaise ? g.perCyclePaise : g.remainingPaise;
    if (share > left) share = left;
    shares[g.id] = share;
    left -= share;
  }
  return shares;
}

/// What the planner starts from for each goal: its own plan if it has one, else what it needs.
Map<String, int> startingAmounts(List<Goal> goals) =>
    {for (final g in goals) if (g.open) g.id: g.plannedPaise ?? g.perCyclePaise};

/// "Put aside ₹1,000 more a cycle and it's reached in March, 5 months sooner."
({int perCyclePaise, int cycles, String finish, int monthsSooner})? whatIf(Goal goal, int extra, String cycleEnd) {
  final now = goal.plannedPaise ?? goal.perCyclePaise;
  final per = now + extra;
  final cycles = cyclesToFinish(goal.remainingPaise, per);
  final before = cyclesToFinish(goal.remainingPaise, now);
  if (cycles == null) return null;
  final finish = finishDate(cycleEnd, cycles);
  final sooner = before == null ? 0 : monthsBetween(finish, finishDate(cycleEnd, before));
  return (perCyclePaise: per, cycles: cycles, finish: finish, monthsSooner: sooner < 0 ? 0 : sooner);
}

// ---- the leftover sweep ----

/// Wants money left over in the last finished cycle, offered to a goal in the first [days] days of
/// the next one. Null when nothing was left, nothing was logged, or it's too late.
({String periodStart, int wantsLeftPaise})? leftover(List<CycleTotals> history, String today, {int days = 10}) {
  final finished = [
    for (final h in history)
      if (h.cycle.periodEnd.compareTo(today) < 0 && h.expenseCount > 0) h,
  ];
  if (finished.isEmpty) return null;
  final last = finished.last;
  final p = last.cycle.periodEnd.split('-').map(int.parse).toList();
  final deadline = DateTime.utc(p[0], p[1], p[2] + days).toIso8601String().substring(0, 10);
  final left = last.cycle.wantsPaise - last.wantsSpentPaise;
  if (left < 100 || today.compareTo(deadline) > 0) return null;
  return (periodStart: last.cycle.periodStart, wantsLeftPaise: left ~/ 100 * 100);
}

// ---- templates ----

typedef GoalTemplate = ({
  String key,
  String label,
  int targetPaise,
  String targetDate,
  GoalPriority priority,
  GoalHorizon horizon,
});

/// Starting points sized to this income: an emergency fund of three months of needs, a trip of one
/// month's income, and so on. Each date is when half the savings plan a cycle would reach it.
List<GoalTemplate> goalTemplates(GoalsOverview o, String today) {
  final income = o.incomePaise;
  final needsRaw = income - o.wantsPlanPaise - o.plannedSavingsPaise;
  final needs = needsRaw < 0 ? 0 : needsRaw;
  final pace = o.plannedSavingsPaise ~/ 2 < 100 ? 100 : o.plannedSavingsPaise ~/ 2;
  GoalTemplate make(String key, String label, int target, GoalPriority priority, int minMonths) {
    final rounded = (target / 100000).round() * 100000;
    final targetPaise = rounded < 100000 ? 100000 : rounded;
    var months = (targetPaise + pace - 1) ~/ pace;
    if (months < minMonths) months = minMonths;
    if (months > 360) months = 360;
    return (
      key: key,
      label: label,
      targetPaise: targetPaise,
      targetDate: addMonths(today, months),
      priority: priority,
      horizon: months > 12 ? GoalHorizon.long : GoalHorizon.short,
    );
  }

  return [
    make('emergency', 'Emergency fund', needs * 3, GoalPriority.high, 6),
    make('trip', 'Trip', income, GoalPriority.medium, 3),
    make('gadget', 'New phone or laptop', income * 2, GoalPriority.medium, 4),
    make('bike', 'Bike', income * 4, GoalPriority.low, 6),
    make('wedding', 'Wedding', income * 12, GoalPriority.medium, 12),
  ];
}

// ---- the progress line ----

/// What was saved after each entry of the history, oldest first (history comes newest first).
List<({String date, int savedPaise})> progressPoints(List<GoalContribution> history) {
  var total = 0;
  return [
    for (final c in history.reversed)
      () {
        total += c.amountPaise;
        return (date: c.createdAt.substring(0, 10), savedPaise: total < 0 ? 0 : total);
      }(),
  ];
}

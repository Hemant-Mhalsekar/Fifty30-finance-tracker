import '../data/models.dart';
import 'dates.dart';
import 'money.dart';
import 'reports.dart';

// The app's copy of the website's reportFacts.ts: Fifty30 works out every figure the Reports page
// shows here; nothing is estimated by AI. Keep the two in step.

int _roundTo(num paise, int step) => jsRound(paise / step) * step;
const _rupees100 = 10000;

class Projection {
  const Projection({
    required this.spentPaise,
    required this.planPaise,
    required this.day,
    required this.totalDays,
    required this.projectedPaise,
    required this.projectedSavedPaise,
    required this.incomePaise,
  });

  final int spentPaise;
  final int planPaise;
  final int day;
  final int totalDays;

  /// Needs + wants by the cycle's last day at the pace so far; null in the first two days.
  final int? projectedPaise;

  /// Income - projected needs and wants; null when there is no projection.
  final int? projectedSavedPaise;
  final int incomePaise;
}

/// Needs and wants paid in one go, like rent: over a tenth of the needs + wants plan. They count once.
int oneOffs(CycleReport report, List<Expense> expenses, [BudgetType? type]) {
  final plan = report.needs.allocatedPaise + report.wants.allocatedPaise;
  return expenses
      .where((e) =>
          e.type != BudgetType.investment && (type == null || e.type == type) && plan > 0 && e.amountPaise > plan / 10)
      .fold(0, (t, e) => t + e.amountPaise);
}

int? _pace(int spent, int big, int elapsed, int total) {
  if (elapsed >= total) return spent;
  if (elapsed < 3) return null;
  return _roundTo(spent + (spent - big) / elapsed * (total - elapsed), _rupees100);
}

Projection projection(CycleReport report, [List<Expense> expenses = const []]) {
  final spent = report.needs.spentPaise + report.wants.spentPaise;
  final plan = report.needs.allocatedPaise + report.wants.allocatedPaise;
  final income = incomeOf(report.cycle);
  final projected = _pace(spent, oneOffs(report, expenses), report.daysElapsed, report.daysTotal);
  return Projection(
    spentPaise: spent,
    planPaise: plan,
    day: report.daysElapsed,
    totalDays: report.daysTotal,
    projectedPaise: projected,
    projectedSavedPaise: projected == null ? null : income - projected,
    incomePaise: income,
  );
}

int _spendOf(List<DailySpend> daily, String from, String to) => daily
    .where((r) => r.type != BudgetType.investment && r.date.compareTo(from) >= 0 && r.date.compareTo(to) <= 0)
    .fold(0, (t, r) => t + r.spentPaise);

/// The first day a need or want was logged in the weekly data, or null. Investments are savings,
/// not spending, so one logged earlier doesn't start the weeks.
String? firstLogged(WeeklyData data) {
  String? first;
  for (final r in data.daily) {
    if (r.type == BudgetType.investment) continue;
    if (first == null || r.date.compareTo(first) < 0) first = r.date;
  }
  return first;
}

String mondayOf(String iso) => addDays(iso, -(parseIsoDate(iso).weekday - 1));

class WeekComparison {
  const WeekComparison({
    required this.thisWeekPaise,
    required this.sameDaysLastWeekPaise,
    required this.lastWeekPaise,
    required this.pct,
  });

  final int thisWeekPaise;

  /// Last week over the same days (Monday up to the same weekday as today).
  final int sameDaysLastWeekPaise;
  final int lastWeekPaise;
  final int? pct;
}

/// This week so far against the same days of last week; null when nothing was logged before this week.
WeekComparison? weekComparison(WeeklyData data) {
  final today = data.to;
  final monday = mondayOf(today);
  final first = firstLogged(data);
  if (first == null || first.compareTo(monday) >= 0) return null;
  final lastMonday = addDays(monday, -7);
  final now = _spendOf(data.daily, monday, today);
  final then = _spendOf(data.daily, lastMonday, addDays(today, -7));
  return WeekComparison(
    thisWeekPaise: now,
    sameDaysLastWeekPaise: then,
    lastWeekPaise: _spendOf(data.daily, lastMonday, addDays(lastMonday, 6)),
    pct: then > 0 ? jsRound((now - then) * 100 / then) : null,
  );
}

const weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class WeekdayRow {
  WeekdayRow(this.day);

  final String day;
  int averagePaise = 0;
  int totalPaise = 0;
  int count = 0;
}

/// Average needs + wants per weekday, from the first day anything was logged to today.
List<WeekdayRow> byWeekday(WeeklyData data) {
  final rows = [for (final d in weekdays) WeekdayRow(d)];
  final first = firstLogged(data);
  if (first == null) return rows;
  for (var d = first; d.compareTo(data.to) <= 0; d = addDays(d, 1)) {
    final row = rows[parseIsoDate(d).weekday - 1];
    row.count += 1;
    row.totalPaise += _spendOf(data.daily, d, d);
  }
  for (final r in rows) {
    r.averagePaise = r.count > 0 ? _roundTo(r.totalPaise / r.count, 100) : 0;
  }
  return rows;
}

/// Days logged so far, so a weekday pattern is only told once there is enough of it.
int daysCovered(WeeklyData data) {
  final first = firstLogged(data);
  return first == null ? 0 : daysBetween(first, data.to);
}

class SavingChance {
  const SavingChance({required this.key, required this.title, required this.detail, required this.savesPaise});

  final String key;
  final String title;
  final String detail;

  /// What the change would keep each cycle.
  final int savesPaise;
}

int _perCycle(RecurringExpense r) => switch (r.schedule.frequency) {
      Frequency.weekly => jsRound(r.amountPaise * 52 / 12),
      Frequency.yearly => jsRound(r.amountPaise / 12),
      Frequency.monthly => r.amountPaise,
    };

/// Real places to cut back: wants heading over plan, wants bought often, and recurring wants.
List<SavingChance> savingChances(CycleReport report, List<RecurringExpense> recurring,
    [List<Expense> expenses = const []]) {
  final chances = <SavingChance>[];
  final wantsPlan = report.wants.allocatedPaise;
  if (report.daysElapsed < report.daysTotal) {
    final projected = _pace(report.wants.spentPaise, oneOffs(report, expenses, BudgetType.want), report.daysElapsed,
        report.daysTotal);
    if (projected != null && wantsPlan > 0 && projected > wantsPlan) {
      chances.add(SavingChance(
        key: 'wants-pace',
        title: 'Wants are heading over plan',
        detail: "At this pace wants reach about ${formatPaiseShort(projected)} by the cycle's end, "
            '${formatPaiseShort(projected - wantsPlan)} over your ${formatPaiseShort(wantsPlan)} plan.',
        savesPaise: projected - wantsPlan,
      ));
    }
  }
  final often = report.categories
      .where((c) => c.type == BudgetType.want && c.expenseCount >= 3 && c.spentPaise > 0)
      .toList()
    ..sort((a, b) => b.spentPaise - a.spentPaise);
  for (final c in often.take(3)) {
    final half = c.expenseCount ~/ 2;
    final saves = _roundTo(c.spentPaise * half / c.expenseCount, 1000);
    chances.add(SavingChance(
      key: 'often-${c.categoryId}',
      title: '${c.name}: ${c.expenseCount} times this cycle',
      detail: '${formatPaiseShort(c.spentPaise)} so far, about '
          '${formatPaiseShort(_roundTo(c.spentPaise / c.expenseCount, 100))} each. '
          '$half fewer would keep about ${formatPaiseShort(saves)}.',
      savesPaise: saves,
    ));
  }
  final wants = recurring.where((r) => !r.paused && r.type == BudgetType.want).toList();
  if (wants.isNotEmpty) {
    final total = wants.fold(0, (t, r) => t + _perCycle(r));
    final biggest = ([...wants]..sort((a, b) => _perCycle(b) - _perCycle(a))).first;
    chances.add(SavingChance(
      key: 'recurring-wants',
      title: '${wants.length} recurring ${wants.length == 1 ? 'want' : 'wants'}: ${formatPaiseShort(total)} a cycle',
      detail: 'The biggest is ${biggest.description.isEmpty ? 'one payment' : biggest.description} at '
          '${formatPaiseShort(_perCycle(biggest))} a cycle. Cancel what you no longer use.',
      savesPaise: _perCycle(biggest),
    ));
  }
  return chances;
}

/// The biggest needs and wants, biggest first.
List<Expense> topExpenses(List<Expense> items, [int count = 5]) {
  final list = items.where((e) => e.type != BudgetType.investment).toList()
    ..sort((a, b) {
      final byAmount = b.amountPaise - a.amountPaise;
      return byAmount != 0 ? byAmount : b.expenseDate.compareTo(a.expenseDate);
    });
  return list.take(count).toList();
}

/// Plain sentences from Fifty30's own figures, most useful first; at most four.
List<String> highlightLines(CycleReport report, WeekComparison? week, List<WeekdayRow> days, int coveredDays,
    [List<Expense> expenses = const []]) {
  final lines = <String>[];
  final p = projection(report, expenses);
  final spending = report.categories.where((c) => c.type != BudgetType.investment && c.spentPaise > 0).toList()
    ..sort((a, b) => b.spentPaise - a.spentPaise);
  final total = spending.fold(0, (t, c) => t + c.spentPaise);
  if (spending.isNotEmpty && total > 0) {
    final top = spending.first;
    lines.add('${top.name} is ${jsRound(top.spentPaise * 100 / total)}% of your spending: '
        '${formatPaiseShort(top.spentPaise)} across ${top.expenseCount} ${top.expenseCount == 1 ? 'expense' : 'expenses'}.');
  }
  final projected = p.projectedPaise;
  if (projected != null && p.day < p.totalDays && p.planPaise > 0) {
    lines.add(projected > p.planPaise
        ? "At this pace you'll spend about ${formatPaiseShort(projected)} this cycle, "
            '${formatPaiseShort(projected - p.planPaise)} over your ${formatPaiseShort(p.planPaise)} plan.'
        : "At this pace you'll spend about ${formatPaiseShort(projected)} this cycle, "
            'within your ${formatPaiseShort(p.planPaise)} plan.');
  }
  final pct = week?.pct;
  if (week != null && pct != null && pct.abs() >= 10) {
    lines.add('This week: ${formatPaiseShort(week.thisWeekPaise)}, ${pct.abs()}% ${pct > 0 ? 'more' : 'less'} '
        'than the same days last week (${formatPaiseShort(week.sameDaysLastWeekPaise)}).');
  }
  if (coveredDays >= 14 && days.length == 7) {
    final weekend = (days[5].averagePaise + days[6].averagePaise) / 2;
    final weekday = days.take(5).fold(0, (t, r) => t + r.averagePaise) / 5;
    if (weekday > 0 && weekend >= weekday * 1.5) {
      lines.add('You spend more at weekends: about ${formatPaiseShort(_roundTo(weekend, 100))} a day, '
          'against ${formatPaiseShort(_roundTo(weekday, 100))} on weekdays.');
    }
  }
  return lines.take(4).toList();
}

// ---- the Cycles view ----

class CategoryChange {
  const CategoryChange({
    required this.key,
    required this.name,
    required this.nowPaise,
    required this.beforePaise,
    required this.pct,
  });

  final String key;
  final String name;

  /// Spent in the later and the earlier month.
  final int nowPaise;
  final int beforePaise;
  final int? pct;

  int get diffPaise => nowPaise - beforePaise;
}

/// The categories that moved most between two months, biggest change first; unchanged ones left out.
List<CategoryChange> categoryChanges(List<CategoryTrend> categories, int now, int before, [int max = 5]) {
  final changes = [
    for (final c in categories)
      CategoryChange(
        key: c.key,
        name: c.name,
        nowPaise: now < c.perCycle.length ? c.perCycle[now] : 0,
        beforePaise: before < c.perCycle.length ? c.perCycle[before] : 0,
        pct: (before < c.perCycle.length ? c.perCycle[before] : 0) > 0
            ? jsRound((c.perCycle[now] - c.perCycle[before]) * 100 / c.perCycle[before])
            : null,
      ),
  ].where((c) => c.diffPaise != 0).toList()
    ..sort((a, b) {
      final bySize = b.diffPaise.abs() - a.diffPaise.abs();
      return bySize != 0 ? bySize : a.name.compareTo(b.name);
    });
  return changes.take(max).toList();
}

/// How dark a heatmap cell is, 0 (nothing) to 4 (the row's biggest month).
int heatLevel(int value, int rowMax) {
  if (value <= 0 || rowMax <= 0) return 0;
  return (value / rowMax * 4).ceil().clamp(1, 4);
}

class PaymentShare {
  PaymentShare(this.method);

  /// Null: "not set".
  final PaymentMethod? method;
  int totalPaise = 0;
  int count = 0;
  int sharePct = 0;
}

/// Needs and wants by how they were paid, biggest first, "not set" last. Empty when none says.
List<PaymentShare> paymentBreakdown(List<Expense> items) {
  final spending = items.where((e) => e.type != BudgetType.investment).toList();
  if (!spending.any((e) => e.paymentMethod != null)) return const [];
  final total = spending.fold(0, (t, e) => t + e.amountPaise);
  final by = <PaymentMethod?, PaymentShare>{};
  for (final e in spending) {
    final row = by.putIfAbsent(e.paymentMethod, () => PaymentShare(e.paymentMethod));
    row.totalPaise += e.amountPaise;
    row.count += 1;
  }
  for (final r in by.values) {
    r.sharePct = total > 0 ? jsRound(r.totalPaise * 100 / total) : 0;
  }
  return by.values.toList()
    ..sort((a, b) {
      final unset = (a.method == null ? 1 : 0) - (b.method == null ? 1 : 0);
      return unset != 0 ? unset : b.totalPaise - a.totalPaise;
    });
}

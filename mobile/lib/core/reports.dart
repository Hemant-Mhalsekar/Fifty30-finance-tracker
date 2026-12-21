// The website's report maths (frontend/src/reports.ts), so both show the same figures.
import '../data/models.dart';
import 'dates.dart';
import 'money.dart';

/// JavaScript's Math.round: halves go up, also for negative numbers.
int jsRound(num value) => (value + 0.5).floor();

int incomeOf(Cycle cycle) => cycle.salaryPaise + cycle.bonusPaise;

/// Days from [from] to [to], both included.
int daysBetween(String from, String to) => parseIsoDate(to).difference(parseIsoDate(from)).inDays + 1;

/// The month a cycle is named after: the one its middle day falls in ("Nov 2026").
String cycleMonth(String periodStart, String periodEnd) {
  final middle = parseIsoDate(addDays(periodStart, (daysBetween(periodStart, periodEnd) - 1) ~/ 2));
  return '${monthName(middle.month)} ${middle.year}';
}

/// Saved as a whole percentage of income; null without income.
int? savingsRate(int savedPaise, int incomePaise) => incomePaise > 0 ? jsRound(savedPaise * 100 / incomePaise) : null;

/// Change from [before] to [after] as a whole percentage; null when there is nothing to compare with.
int? changePct(int after, int before) => before > 0 ? jsRound((after - before) * 100 / before) : null;

String percent(int? value) => value == null ? '–' : '$value%';

String signedPercent(int? value) => value == null ? '–' : '${value > 0 ? '+' : ''}$value%';

// Finished, and something was logged: the only cycles whose "saved" means anything.
bool countsAsSaved(CycleTotals item, String today) => item.cycle.periodEnd.compareTo(today) < 0 && item.expenseCount > 0;

bool _contains(Cycle c, String day) => c.periodStart.compareTo(day) <= 0 && day.compareTo(c.periodEnd) <= 0;

String _typeWord(BudgetType type) => type == BudgetType.need ? 'needs' : 'wants';

// ---- weeks ----

class WeekRow {
  const WeekRow(this.start, this.end, this.current, this.needsPaise, this.wantsPaise, this.investedPaise, this.planPaise);

  final String start;
  final String end;

  /// The week that contains today; its plan is still the whole week's.
  final bool current;
  final int needsPaise;
  final int wantsPaise;
  final int investedPaise;

  /// Needs + wants plan for the 7 days, prorated per day from each day's cycle. Whole rupees.
  final int planPaise;

  int get spentPaise => needsPaise + wantsPaise;
}

/// Splits the weekly data into Monday-to-Sunday weeks, oldest first.
List<WeekRow> weekRows(WeeklyData data) {
  final rows = <WeekRow>[];
  for (var start = data.from; start.compareTo(data.to) <= 0; start = addDays(start, 7)) {
    final end = addDays(start, 6);
    var plan = 0.0;
    for (var d = start; d.compareTo(end) <= 0; d = addDays(d, 1)) {
      for (final c in data.cycles) {
        if (_contains(c, d)) {
          plan += (c.needsPaise + c.wantsPaise) / daysBetween(c.periodStart, c.periodEnd);
          break;
        }
      }
    }
    int sum(BudgetType type) => data.daily
        .where((r) => r.type == type && r.date.compareTo(start) >= 0 && r.date.compareTo(end) <= 0)
        .fold<int>(0, (t, r) => t + r.spentPaise);
    rows.add(WeekRow(
      start,
      end,
      start.compareTo(data.to) <= 0 && data.to.compareTo(end) <= 0,
      sum(BudgetType.need),
      sum(BudgetType.want),
      sum(BudgetType.investment),
      jsRound(plan / 100) * 100,
    ));
  }
  return rows;
}

// ---- pay cycles ----

class MonthRow {
  MonthRow(this.item, String today)
      : month = cycleMonth(item.cycle.periodStart, item.cycle.periodEnd),
        current = _contains(item.cycle, today),
        counted = countsAsSaved(item, today);

  final CycleTotals item;
  final String month;
  final bool current;

  /// Finished with at least one expense; only then is "saved" a real figure.
  final bool counted;

  int get incomePaise => incomeOf(item.cycle);
  int get planPaise => item.cycle.needsPaise + item.cycle.wantsPaise;
  int get spentPaise => item.needsSpentPaise + item.wantsSpentPaise;
}

/// One row per pay cycle, the latest [limit] up to today, oldest first.
List<MonthRow> monthRows(List<CycleTotals> items, String today, {int limit = 12}) {
  final started = [for (final i in items) if (i.cycle.periodStart.compareTo(today) <= 0) i];
  return [for (final i in started.skip(started.length > limit ? started.length - limit : 0)) MonthRow(i, today)];
}

class YearRow {
  YearRow(this.year);

  final int year;
  int cycles = 0;
  int incomePaise = 0;
  int needsPaise = 0;
  int wantsPaise = 0;
  int investedPaise = 0;

  /// Only finished cycles with at least one expense, as in the savings report.
  int savedPaise = 0;
  int savedCycles = 0;
}

/// Cycles grouped by the calendar year they start in, oldest first.
List<YearRow> yearRows(List<CycleTotals> items, String today) {
  final years = <int, YearRow>{};
  for (final item in items) {
    final year = int.parse(item.cycle.periodStart.substring(0, 4));
    final row = years.putIfAbsent(year, () => YearRow(year));
    row.cycles += 1;
    row.incomePaise += incomeOf(item.cycle);
    row.needsPaise += item.needsSpentPaise;
    row.wantsPaise += item.wantsSpentPaise;
    row.investedPaise += item.investedPaise;
    if (countsAsSaved(item, today)) {
      row.savedPaise += item.savedPaise;
      row.savedCycles += 1;
    }
  }
  return years.values.toList()..sort((a, b) => a.year.compareTo(b.year));
}

// ---- savings ----

class SavingsSummary {
  const SavingsSummary({
    required this.rows,
    required this.totalSavedPaise,
    required this.openingPaise,
    required this.totalInvestedPaise,
    required this.skipped,
    required this.current,
  });

  /// Finished cycles with at least one expense, oldest first, with a running total of saved.
  final List<({CycleTotals item, int runningPaise})> rows;
  final int totalSavedPaise;
  final int openingPaise;
  final int totalInvestedPaise;

  /// Finished cycles with nothing logged: they would count as saving the whole salary.
  final int skipped;

  /// The cycle containing today, shown on its own because it is not finished.
  final CycleTotals? current;

  int get totalWithOpeningPaise => openingPaise + totalSavedPaise;
}

SavingsSummary savingsSummary(List<CycleTotals> items, String today, {int openingPaise = 0}) {
  final rows = <({CycleTotals item, int runningPaise})>[];
  var saved = 0;
  var invested = 0;
  var skipped = 0;
  CycleTotals? current;
  for (final item in items) {
    if (_contains(item.cycle, today)) {
      current = item;
      continue;
    }
    if (item.cycle.periodEnd.compareTo(today) >= 0) continue;
    if (!countsAsSaved(item, today)) {
      skipped++;
      continue;
    }
    saved += item.savedPaise;
    invested += item.investedPaise;
    rows.add((item: item, runningPaise: openingPaise + saved));
  }
  return SavingsSummary(
    rows: rows,
    totalSavedPaise: saved,
    openingPaise: openingPaise,
    totalInvestedPaise: invested,
    skipped: skipped,
    current: current,
  );
}

/// Up to three plain sentences about recent pay cycles, as on the website.
List<String> cycleInsights(List<CycleTotals> items, String today) {
  final counted = [for (final i in items) if (countsAsSaved(i, today)) i];
  final out = <String>[];
  if (counted.isNotEmpty) {
    final last = counted.last;
    final month = cycleMonth(last.cycle.periodStart, last.cycle.periodEnd);
    final rate = savingsRate(last.savedPaise, incomeOf(last.cycle));
    final recent = counted.sublist(counted.length > 6 ? counted.length - 6 : 0);
    final rates = [for (final i in recent) savingsRate(i.savedPaise, incomeOf(i.cycle)) ?? 0];
    if (rate != null && rate < 0) {
      out.add('$month ended with a deficit of ${-rate}% of your income.');
    } else if (rate != null && recent.length >= 3) {
      final best = rates.sublist(0, rates.length - 1).reduce((a, b) => a > b ? a : b);
      final average = jsRound(rates.fold<int>(0, (t, r) => t + r) / rates.length);
      out.add(rate > best
          ? 'You saved $rate% of your income in $month, your best in the last ${recent.length} cycles.'
          : 'You saved $rate% of your income in $month; your average over the last ${recent.length} cycles is $average%.');
    } else if (rate != null) {
      out.add('You saved $rate% of your income in $month.');
    }
  }
  final lastFew = counted.sublist(counted.length > 4 ? counted.length - 4 : 0);
  if (lastFew.length >= 2) {
    final wantsOver = lastFew.where((i) => i.wantsSpentPaise > i.cycle.wantsPaise).length;
    final needsOver = lastFew.where((i) => i.needsSpentPaise > i.cycle.needsPaise).length;
    if (wantsOver >= 2) out.add('Wants went over plan in $wantsOver of the last ${lastFew.length} cycles.');
    if (needsOver >= 2) out.add('Needs went over plan in $needsOver of the last ${lastFew.length} cycles.');
    if (wantsOver == 0 && needsOver == 0) {
      out.add('Needs and wants stayed within plan in each of the last ${lastFew.length} cycles.');
    }
  }
  return out.take(3).toList();
}

// ---- categories ----

class CategoryTrend {
  CategoryTrend({
    required this.key,
    required this.categoryId,
    required this.splitByType,
    required this.name,
    required this.type,
    required this.archived,
    required this.perCycle,
  });

  final String key;
  final String categoryId;

  /// Shown as two lines (needs and wants); its expenses must be filtered by type too.
  final bool splitByType;
  final String name;
  final BudgetType type;
  final bool archived;
  final List<int> perCycle;
  int totalPaise = 0;
}

class CategoryTrendSummary {
  const CategoryTrendSummary(this.cycles, this.currentIndex, this.lastIndex, this.beforeIndex, this.categories);

  final List<Cycle> cycles;

  /// Positions in [cycles]; -1 when there is no such cycle.
  final int currentIndex;

  /// The last finished cycle and the one before it.
  final int lastIndex;
  final int beforeIndex;

  /// Needs and wants categories, biggest total first. Investments are savings, so left out.
  final List<CategoryTrend> categories;
}

CategoryTrendSummary categoryTrends(CategoryTrendsData data, String today) {
  final position = {for (var i = 0; i < data.cycles.length; i++) data.cycles[i].periodStart: i};
  final spending = [
    for (final r in data.rows)
      if (r.type != BudgetType.investment && position.containsKey(r.periodStart)) r,
  ];
  // "Other" is logged as a need or a want; when both show up they become two lines.
  final types = <String, Set<BudgetType>>{};
  for (final r in spending) {
    types.putIfAbsent(r.categoryId, () => {}).add(r.type);
  }
  final byKey = <String, CategoryTrend>{};
  for (final r in spending) {
    final key = '${r.categoryId}:${r.type.apiName}';
    final split = types[r.categoryId]!.length > 1;
    final trend = byKey.putIfAbsent(
      key,
      () => CategoryTrend(
        key: key,
        categoryId: r.categoryId,
        splitByType: split,
        name: split ? '${r.name} (${_typeWord(r.type)})' : r.name,
        type: r.type,
        archived: r.archived,
        perCycle: List.filled(data.cycles.length, 0),
      ),
    );
    trend.perCycle[position[r.periodStart]!] += r.spentPaise;
    trend.totalPaise += r.spentPaise;
  }
  final finished = [for (var i = 0; i < data.cycles.length; i++) if (data.cycles[i].periodEnd.compareTo(today) < 0) i];
  return CategoryTrendSummary(
    data.cycles,
    data.cycles.indexWhere((c) => _contains(c, today)),
    finished.isNotEmpty ? finished.last : -1,
    finished.length >= 2 ? finished[finished.length - 2] : -1,
    byKey.values.toList()
      ..sort((a, b) => b.totalPaise != a.totalPaise ? b.totalPaise.compareTo(a.totalPaise) : a.name.compareTo(b.name)),
  );
}

// Changes smaller than this, or from a base smaller than ₹500, are noise rather than news.
const _minChangePct = 20;
const _minBasePaise = 50000;

/// Up to three sentences: the biggest category last cycle, and what grew or shrank the most.
List<String> categoryInsights(CategoryTrendSummary summary) {
  final last = summary.lastIndex;
  final before = summary.beforeIndex;
  if (last < 0) return const [];
  final out = <String>[];
  String monthOf(int i) => cycleMonth(summary.cycles[i].periodStart, summary.cycles[i].periodEnd);
  final categories = summary.categories;
  final lastTotal = categories.fold<int>(0, (t, c) => t + c.perCycle[last]);
  final byLast = [...categories]..sort((a, b) => b.perCycle[last].compareTo(a.perCycle[last]));
  if (byLast.isNotEmpty && lastTotal > 0 && byLast.first.perCycle[last] > 0) {
    final top = byLast.first;
    final share = jsRound(top.perCycle[last] * 100 / lastTotal);
    out.add('${top.name} was your biggest spend in ${monthOf(last)}: ${formatPaiseShort(top.perCycle[last])}, $share% of needs and wants.');
  }
  if (before >= 0) {
    final changes = [
      for (final c in categories)
        if (c.perCycle[before] >= _minBasePaise) (c: c, pct: changePct(c.perCycle[last], c.perCycle[before])!),
    ];
    final ups = changes.where((x) => x.pct >= _minChangePct).toList()..sort((a, b) => b.pct.compareTo(a.pct));
    final downs = changes.where((x) => x.pct <= -_minChangePct).toList()..sort((a, b) => a.pct.compareTo(b.pct));
    String diff(CategoryTrend c) => formatPaiseShort((c.perCycle[last] - c.perCycle[before]).abs());
    if (ups.isNotEmpty) {
      final up = ups.first;
      out.add('${up.c.name} went up ${up.pct}% in ${monthOf(last)} (${diff(up.c)} more than ${monthOf(before)}).');
    }
    if (downs.isNotEmpty) {
      final down = downs.first;
      out.add('${down.c.name} went down ${-down.pct}% in ${monthOf(last)} (${diff(down.c)} less than ${monthOf(before)}).');
    }
  }
  return out.take(3).toList();
}

// ---- this cycle ----

enum Spending { need, want, both }

class PaceComparison {
  const PaceComparison(this.day, this.nowPaise, this.thenPaise, this.pct);

  /// Day of the cycle (1 = pay day) both cycles are measured at.
  final int day;
  final int nowPaise;
  final int thenPaise;

  /// null when the previous cycle had spent nothing by then.
  final int? pct;
}

int _spentThrough(List<DailySpend> daily, String through, Spending which) => daily
    .where((r) =>
        r.date.compareTo(through) <= 0 &&
        switch (which) {
          Spending.both => r.type != BudgetType.investment,
          Spending.need => r.type == BudgetType.need,
          Spending.want => r.type == BudgetType.want,
        })
    .fold<int>(0, (t, r) => t + r.spentPaise);

/// This cycle's spending so far against the previous cycle's by the same day of the cycle.
PaceComparison? samePointLastCycle(CycleReport current, CycleReport? previous, Spending which) {
  if (previous == null) return null;
  final day = current.daysElapsed;
  final sameDay = addDays(previous.cycle.periodStart, day - 1);
  final through = sameDay.compareTo(previous.cycle.periodEnd) < 0 ? sameDay : previous.cycle.periodEnd;
  final now = _spentThrough(current.daily, current.cycle.periodEnd, which);
  final then = _spentThrough(previous.daily, through, which);
  return PaceComparison(day, now, then, changePct(now, then));
}

class CategoryShare {
  const CategoryShare({
    required this.categoryId,
    required this.name,
    required this.type,
    required this.splitByType,
    required this.spentPaise,
    required this.lastCyclePaise,
  });

  final String categoryId;
  final String name;
  final BudgetType type;
  final bool splitByType;
  final int spentPaise;

  /// The whole previous cycle; null when there is none.
  final int? lastCyclePaise;
}

/// Needs and wants categories of a cycle, biggest first, with last cycle's amount.
List<CategoryShare> categoryShares(CycleReport current, CycleReport? previous) {
  final rows = [
    for (final c in current.categories)
      if (c.type != BudgetType.investment && c.spentPaise > 0) c,
  ];
  final types = <String, Set<BudgetType>>{};
  for (final c in rows) {
    types.putIfAbsent(c.categoryId, () => {}).add(c.type);
  }
  return [
    for (final c in rows)
      () {
        final split = types[c.categoryId]!.length > 1;
        int? before;
        if (previous != null) {
          before = 0;
          for (final p in previous.categories) {
            if (p.categoryId == c.categoryId && p.type == c.type) before = p.spentPaise;
          }
        }
        return CategoryShare(
          categoryId: c.categoryId,
          name: split ? '${c.name} (${_typeWord(c.type)})' : c.name,
          type: c.type,
          splitByType: split,
          spentPaise: c.spentPaise,
          lastCyclePaise: before,
        );
      }(),
  ]..sort((a, b) => b.spentPaise != a.spentPaise ? b.spentPaise.compareTo(a.spentPaise) : a.name.compareTo(b.name));
}

/// The Expenses tab filtered to one category within a date range.
String categoryExpensesPath({
  required String categoryId,
  required BudgetType type,
  required bool splitByType,
  required String from,
  required String to,
}) =>
    Uri(path: '/expenses', queryParameters: {
      'categoryId': categoryId,
      'from': from,
      'to': to,
      if (splitByType) 'type': type.apiName,
    }).toString();

// ---- year in review ----

class YearCategory {
  YearCategory(this.categoryId, this.name, this.type);

  final String categoryId;
  String name;
  final BudgetType type;
  bool splitByType = false;
  int spentPaise = 0;
}

class YearReview {
  const YearReview({
    required this.year,
    required this.from,
    required this.to,
    required this.cycles,
    required this.complete,
    required this.incomePaise,
    required this.needsPaise,
    required this.wantsPaise,
    required this.investedPaise,
    required this.savedPaise,
    required this.savedCycles,
    required this.savingsRatePct,
    required this.needsOverCycles,
    required this.wantsOverCycles,
    required this.best,
    required this.worst,
    required this.categories,
    required this.categoriesTotalPaise,
  });

  final int year;
  final String from;
  final String to;
  final int cycles;

  /// Every cycle of the year has ended.
  final bool complete;
  final int incomePaise;
  final int needsPaise;
  final int wantsPaise;
  final int investedPaise;
  final int savedPaise;
  final int savedCycles;
  final int? savingsRatePct;
  final int needsOverCycles;
  final int wantsOverCycles;
  final ({String month, int ratePct})? best;
  final ({String month, int ratePct})? worst;

  /// Needs and wants only, biggest first.
  final List<YearCategory> categories;
  final int categoriesTotalPaise;
}

YearReview? yearReview(List<CycleTotals> items, List<CycleCategorySpend> categoryRows, int year, String today) {
  final inYear = [for (final i in items) if (int.parse(i.cycle.periodStart.substring(0, 4)) == year) i];
  if (inYear.isEmpty) return null;
  final counted = [for (final i in inYear) if (countsAsSaved(i, today)) i];
  int sum(List<CycleTotals> list, int Function(CycleTotals) pick) => list.fold<int>(0, (t, i) => t + pick(i));
  String month(CycleTotals i) => cycleMonth(i.cycle.periodStart, i.cycle.periodEnd);

  final rated = [for (final i in counted) (month: month(i), ratePct: savingsRate(i.savedPaise, incomeOf(i.cycle)) ?? 0)];
  // Best and toughest only mean something with two or more cycles to compare (stable sort, like JS).
  final byRate = rated.length >= 2 ? _stableSorted(rated, (a, b) => b.ratePct.compareTo(a.ratePct)) : const <({String month, int ratePct})>[];

  final totals = <String, YearCategory>{};
  final types = <String, Set<BudgetType>>{};
  for (final row in categoryRows) {
    if (row.type == BudgetType.investment) continue;
    final entry = totals.putIfAbsent('${row.categoryId}:${row.type.apiName}', () => YearCategory(row.categoryId, row.name, row.type));
    entry.spentPaise += row.spentPaise;
    types.putIfAbsent(row.categoryId, () => {}).add(row.type);
  }
  final categories = [
    for (final c in totals.values)
      if (c.spentPaise > 0)
        c
          ..splitByType = types[c.categoryId]!.length > 1
          ..name = types[c.categoryId]!.length > 1 ? '${c.name} (${_typeWord(c.type)})' : c.name,
  ]..sort((a, b) => b.spentPaise != a.spentPaise ? b.spentPaise.compareTo(a.spentPaise) : a.name.compareTo(b.name));

  final saved = sum(counted, (i) => i.savedPaise);
  final countedIncome = sum(counted, (i) => incomeOf(i.cycle));
  return YearReview(
    year: year,
    from: inYear.first.cycle.periodStart,
    to: inYear.last.cycle.periodEnd,
    cycles: inYear.length,
    complete: inYear.every((i) => i.cycle.periodEnd.compareTo(today) < 0),
    incomePaise: sum(inYear, (i) => incomeOf(i.cycle)),
    needsPaise: sum(inYear, (i) => i.needsSpentPaise),
    wantsPaise: sum(inYear, (i) => i.wantsSpentPaise),
    investedPaise: sum(inYear, (i) => i.investedPaise),
    savedPaise: saved,
    savedCycles: counted.length,
    savingsRatePct: counted.isNotEmpty ? savingsRate(saved, countedIncome) : null,
    needsOverCycles: inYear.where((i) => i.needsSpentPaise > i.cycle.needsPaise).length,
    wantsOverCycles: inYear.where((i) => i.wantsSpentPaise > i.cycle.wantsPaise).length,
    best: byRate.isNotEmpty ? byRate.first : null,
    worst: byRate.length >= 2 ? byRate.last : null,
    categories: categories,
    categoriesTotalPaise: categories.fold<int>(0, (t, c) => t + c.spentPaise),
  );
}

List<T> _stableSorted<T>(List<T> list, int Function(T, T) compare) {
  final indexed = [for (var i = 0; i < list.length; i++) (i, list[i])];
  indexed.sort((a, b) {
    final c = compare(a.$2, b.$2);
    return c != 0 ? c : a.$1.compareTo(b.$1);
  });
  return [for (final e in indexed) e.$2];
}

String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

/// Plain sentences for the year in review, most important first.
List<String> yearReviewLines(YearReview review) {
  final lines = <String>[];
  final when = review.complete ? 'in ${review.year}' : 'in ${review.year} so far';
  if (review.savingsRatePct != null) {
    lines.add(review.savedPaise < 0
        ? 'Spending was ${formatPaiseShort(-review.savedPaise)} more than your income $when, over ${_plural(review.savedCycles, 'finished cycle')}.'
        : 'You saved ${formatPaiseShort(review.savedPaise)} $when, ${review.savingsRatePct}% of your income over ${_plural(review.savedCycles, 'finished cycle')}.');
  }
  final best = review.best;
  final worst = review.worst;
  if (best != null && worst != null && best.ratePct != worst.ratePct) {
    lines.add('Best cycle: ${best.month} (${best.ratePct}% saved). Toughest: ${worst.month} (${worst.ratePct}%).');
  }
  if (review.categories.isNotEmpty && review.categoriesTotalPaise > 0) {
    final top = review.categories.first;
    final share = jsRound(top.spentPaise * 100 / review.categoriesTotalPaise);
    lines.add('${top.name} took the most: ${formatPaiseShort(top.spentPaise)}, $share% of needs and wants.');
  }
  if (review.needsOverCycles == 0 && review.wantsOverCycles == 0) {
    lines.add('Needs and wants stayed within plan in every cycle $when.');
  } else {
    final parts = [
      if (review.needsOverCycles > 0) 'needs in ${_plural(review.needsOverCycles, 'cycle')}',
      if (review.wantsOverCycles > 0) 'wants in ${_plural(review.wantsOverCycles, 'cycle')}',
    ];
    lines.add('Over plan: ${parts.join(' and ')} of ${review.cycles}.');
  }
  return lines;
}

/// Years that have cycles, newest first, and the one to open on: January shows last year's review
/// until this year has a finished cycle with expenses.
({List<int> years, int initial}) reviewYears(List<CycleTotals> items, String today) {
  final years = {for (final i in items) int.parse(i.cycle.periodStart.substring(0, 4))}.toList()..sort((a, b) => b.compareTo(a));
  final thisYear = int.parse(today.substring(0, 4));
  final thisYearCounted =
      items.any((i) => i.cycle.periodStart.startsWith('$thisYear') && i.cycle.periodEnd.compareTo(today) < 0 && i.expenseCount > 0);
  final initial = !thisYearCounted && years.contains(thisYear - 1) ? thisYear - 1 : (years.isNotEmpty ? years.first : thisYear);
  return (years: years, initial: initial);
}

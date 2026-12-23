import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/reports.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';
import '../../widgets/category_bars.dart';
import '../../widgets/column_chart.dart';
import '../../widgets/cycle_summary_card.dart';

enum ReportView { cycle, trends, savings }

enum TrendBy { weeks, cycles, categories, years }

const _weeks = 8;
const _trendCycles = 6;
const _monthsShown = 12;
const _topCategories = 4;

/// Reports, like the website: this cycle as a statement, trends by week, cycle, category or year,
/// and savings over time. [view] and [by] come from a link (the weekly reminder opens weeks).
class ReportsScreen extends ConsumerStatefulWidget {
  const ReportsScreen({super.key, this.view, this.by});

  final String? view;
  final String? by;

  @override
  ConsumerState<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends ConsumerState<ReportsScreen> {
  late ReportView _view;
  late TrendBy _by;
  // Bumped by pull to refresh, so every report loads again.
  int _refresh = 0;

  @override
  void initState() {
    super.initState();
    // Links from before the three tabs still open the same report.
    const old = {'weekly': TrendBy.weeks, 'monthly': TrendBy.cycles, 'categories': TrendBy.categories, 'yearly': TrendBy.years};
    final view = widget.view;
    if (view != null && old.containsKey(view)) {
      _view = ReportView.trends;
      _by = old[view]!;
    } else {
      _view = ReportView.values.where((v) => v.name == view).firstOrNull ?? ReportView.cycle;
      _by = TrendBy.values.where((b) => b.name == widget.by).firstOrNull ?? TrendBy.cycles;
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final session = ref.watch(sessionProvider);
    final opening = session is SignedIn ? (session.me.openingBalancePaise ?? 0) : 0;
    final key = ValueKey('$_view-$_by-$_refresh');
    final Widget body = switch (_view) {
      ReportView.cycle => _ThisCycle(key: key),
      ReportView.savings => _CycleReports(key: key, kind: _Kind.savings, openingPaise: opening),
      ReportView.trends => switch (_by) {
          TrendBy.weeks => _WeeklyReport(key: key),
          TrendBy.categories => _CategoryReport(key: key),
          TrendBy.cycles => _CycleReports(key: key, kind: _Kind.monthly, openingPaise: opening),
          TrendBy.years => _CycleReports(key: key, kind: _Kind.yearly, openingPaise: opening),
        },
    };
    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () async => setState(() => _refresh++),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
          children: [
            Text('Reports', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            SegmentedButton<ReportView>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ReportView.cycle, label: Text('This cycle')),
                ButtonSegment(value: ReportView.trends, label: Text('Trends')),
                ButtonSegment(value: ReportView.savings, label: Text('Savings')),
              ],
              selected: {_view},
              onSelectionChanged: (v) => setState(() => _view = v.first),
            ),
            if (_view == ReportView.trends) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 6,
                children: [
                  for (final (b, label) in const [
                    (TrendBy.weeks, 'Weeks'),
                    (TrendBy.cycles, 'Cycles'),
                    (TrendBy.categories, 'Categories'),
                    (TrendBy.years, 'Years'),
                  ])
                    ChoiceChip(
                      label: Text(label),
                      selected: _by == b,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _by = b),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            body,
          ],
        ),
      ),
    );
  }
}

/// Loads once and shows a spinner, an error with Try again, or the report.
class _Loader<T> extends StatefulWidget {
  const _Loader({super.key, required this.load, required this.builder});

  final Future<T> Function() load;
  final Widget Function(BuildContext context, T data) builder;

  @override
  State<_Loader<T>> createState() => _LoaderState<T>();
}

class _LoaderState<T> extends State<_Loader<T>> {
  late Future<T> _future = widget.load();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _future,
      builder: (context, snap) {
        if (snap.hasError) {
          final e = snap.error;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ErrorText(e is ApiException ? e.message : 'Something went wrong'),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => setState(() => _future = widget.load()),
                child: const Text('Try again'),
              ),
            ],
          );
        }
        if (!snap.hasData) {
          return const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()));
        }
        return widget.builder(context, snap.data as T);
      },
    );
  }
}

Widget _gap(List<Widget> children) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < children.length; i++) ...[if (i > 0) const SizedBox(height: 12), children[i]],
      ],
    );

String _rupeesRounded(double paise) => formatPaiseShort(jsRound(paise / 100) * 100);

// ---------------------------------------------------------------- this cycle

class _ThisCycle extends ConsumerWidget {
  const _ThisCycle({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);
    return _Loader<({CycleReport current, CycleReport? previous})>(
      load: () async {
        final current = await repo.currentReport();
        CycleReport? previous;
        try {
          previous = await repo.reportFor(addDays(current.cycle.periodStart, -1));
        } on ApiException catch (e) {
          // A brand-new account has no earlier cycle; that only removes the comparisons.
          if (e.status != 404) rethrow;
        }
        return (current: current, previous: previous);
      },
      builder: (context, data) => _statement(context, data.current, data.previous),
    );
  }

  Widget _statement(BuildContext context, CycleReport current, CycleReport? previous) {
    final p = Palette.of(context);
    final cycle = current.cycle;
    final income = incomeOf(cycle);
    final month = cycleMonth(cycle.periodStart, cycle.periodEnd);
    final previousMonth = previous == null ? null : cycleMonth(previous.cycle.periodStart, previous.cycle.periodEnd);
    final leftToSpend = (current.needs.remainingPaise < 0 ? 0 : current.needs.remainingPaise) +
        (current.wants.remainingPaise < 0 ? 0 : current.wants.remainingPaise);
    // Today included, as on Home: today's money can still be spent.
    final daysLeft = current.daysRemaining + 1;
    final perDay = leftToSpend ~/ daysLeft ~/ 100 * 100;
    final shares = categoryShares(current, previous);
    final today = todayIst();
    final to = cycle.periodEnd.compareTo(today) < 0 ? cycle.periodEnd : today;
    final saved = current.savedPaise;

    return _gap([
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$month cycle so far', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text('${formatRange(cycle.periodStart, cycle.periodEnd)} · day ${current.daysElapsed} of ${current.daysTotal}',
                style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 8),
            _StatementRow(
              label: 'Income',
              value: formatPaiseShort(income),
              note: cycle.bonusPaise > 0
                  ? 'Salary ${formatPaiseShort(cycle.salaryPaise)} + bonus ${formatPaiseShort(cycle.bonusPaise)}'
                  : null,
            ),
            _StatementRow(
              label: 'Needs',
              value: formatPaiseShort(current.needs.spentPaise),
              note: 'of ${formatPaiseShort(current.needs.allocatedPaise)} planned '
                  '(${percent(savingsRate(current.needs.spentPaise, current.needs.allocatedPaise))})',
              pace: samePointLastCycle(current, previous, Spending.need),
            ),
            _StatementRow(
              label: 'Wants',
              value: formatPaiseShort(current.wants.spentPaise),
              note: 'of ${formatPaiseShort(current.wants.allocatedPaise)} planned '
                  '(${percent(savingsRate(current.wants.spentPaise, current.wants.allocatedPaise))})',
              pace: samePointLastCycle(current, previous, Spending.want),
            ),
            _StatementRow(
              label: saved < 0 ? 'Deficit so far' : 'Saved so far',
              value: formatPaiseShort(saved.abs()),
              negative: saved < 0,
              note: '${percent(savingsRate(saved, income))} of income if you stop spending now; '
                  'target ${formatPaiseShort(current.plannedSavingsPaise)}',
            ),
            if (current.investedPaise > 0)
              _StatementRow(
                label: 'Invested',
                value: formatPaiseShort(current.investedPaise),
                note: 'Part of what you saved',
              ),
            _StatementRow(
              label: 'Daily limit',
              value: '${formatPaiseShort(perDay)} a day',
              note: '${formatPaiseShort(leftToSpend)} of needs and wants left for $daysLeft '
                  '${daysLeft == 1 ? 'day' : 'days'}, today included',
              last: true,
            ),
          ],
        ),
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Where it went', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text('Needs and wants by category. Tap one to see its expenses.', style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 8),
            if (shares.isEmpty)
              Text('Nothing spent on needs or wants yet this cycle.', style: TextStyle(color: p.muted))
            else
              CategoryBars(
                compareLabel: previousMonth == null ? '' : 'vs $previousMonth',
                compareAsAmount: true,
                rows: [
                  for (final s in shares)
                    CategoryBar(
                      name: s.name,
                      type: s.type,
                      amountPaise: s.spentPaise,
                      comparePaise: s.lastCyclePaise,
                      path: categoryExpensesPath(
                        categoryId: s.categoryId,
                        type: s.type,
                        splitByType: s.splitByType,
                        from: cycle.periodStart,
                        to: to,
                      ),
                    ),
                ],
              ),
          ],
        ),
      ),
    ]);
  }
}

class _StatementRow extends StatelessWidget {
  const _StatementRow({required this.label, required this.value, this.note, this.pace, this.negative = false, this.last = false});

  final String label;
  final String value;
  final String? note;
  final PaceComparison? pace;
  final bool negative;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final paceText = _paceText(pace);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(border: last ? null : Border(bottom: BorderSide(color: p.border))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 96, child: Text(label, style: TextStyle(color: p.text2))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(value, style: TextStyle(fontWeight: FontWeight.w800, color: negative ? p.danger : null)),
                if (note != null) Text(note!, style: TextStyle(color: p.muted, fontSize: 12)),
                if (paceText != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(
                      paceText.text,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: paceText.up == null ? p.muted : (paceText.up! ? p.wantText : p.saveText),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // "▲ 12% more than by day 11 last cycle (₹4,200)". The arrow and words carry the meaning.
  static ({String text, bool? up})? _paceText(PaceComparison? pace) {
    if (pace == null || (pace.nowPaise == 0 && pace.thenPaise == 0)) return null;
    final by = 'by day ${pace.day} last cycle';
    final pct = pace.pct;
    if (pct == null) return (text: 'Nothing spent $by', up: true);
    if (pct == 0) return (text: 'Same as $by', up: null);
    return (
      text: '${pct > 0 ? '▲' : '▼'} ${pct.abs()}% ${pct > 0 ? 'more' : 'less'} than $by (${formatPaiseShort(pace.thenPaise)})',
      up: pct > 0,
    );
  }
}

// ---------------------------------------------------------------- weeks

class _WeeklyReport extends ConsumerWidget {
  const _WeeklyReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    return _Loader<WeeklyData>(
      load: () => ref.read(repositoryProvider).weekly(weeks: _weeks),
      builder: (context, data) {
        final rows = weekRows(data);
        final thisWeek = rows.where((r) => r.current).firstOrNull;
        // Weeks before the first cycle have no plan and would drag the average down with zeros.
        final past = [for (final r in rows) if (!r.current && r.planPaise > 0) r];
        final average = past.isEmpty ? null : past.fold<int>(0, (t, r) => t + r.spentPaise) / past.length;
        return _gap([
          StatTiles([
            if (thisWeek != null)
              StatTile(
                label: 'This week so far',
                value: formatPaiseShort(thisWeek.spentPaise),
                note: 'Plan for the week ${formatPaiseShort(thisWeek.planPaise)}',
                negative: thisWeek.planPaise > 0 && thisWeek.spentPaise > thisWeek.planPaise,
              ),
            if (average != null)
              StatTile(
                label: past.length == 1 ? 'Last week' : 'Average of the last ${past.length} weeks',
                value: _rupeesRounded(average),
                note: 'Needs and wants',
              ),
          ]),
          ColumnChart(
            title: 'Spending by week',
            subtitle: 'Monday to Sunday',
            legend: [LegendItem('Needs', p.need), LegendItem('Wants', p.want), LegendItem('Weekly plan', p.text, marker: true)],
            columns: [
              for (final r in rows)
                ChartColumn(
                  label: shortDate(r.start),
                  strong: r.current,
                  segments: [ChartSegment(r.needsPaise, p.need), ChartSegment(r.wantsPaise, p.want)],
                  plan: r.planPaise > 0 ? r.planPaise : null,
                  topLabel: formatPaiseCompact(r.spentPaise),
                  topNegative: r.planPaise > 0 && r.spentPaise > r.planPaise,
                  detailTitle: '${formatRange(r.start, r.end)}${r.current ? ' (so far)' : ''}',
                  detailLines: [
                    'Needs ${formatPaiseShort(r.needsPaise)}',
                    'Wants ${formatPaiseShort(r.wantsPaise)}',
                    'Plan ${formatPaiseShort(r.planPaise)}',
                    if (r.investedPaise > 0) 'Invested ${formatPaiseShort(r.investedPaise)}',
                  ],
                ),
            ],
            note: 'The plan is your needs and wants budget spread evenly over each day of the cycle. '
                'Investments are savings, so they are not counted as spending.',
          ),
        ]);
      },
    );
  }
}

// ---------------------------------------------------------------- cycles, years, savings

enum _Kind { monthly, yearly, savings }

class _CycleReports extends ConsumerWidget {
  const _CycleReports({super.key, required this.kind, required this.openingPaise});

  final _Kind kind;
  final int openingPaise;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Loader<List<CycleTotals>>(
      load: () => ref.read(repositoryProvider).allCycles(),
      builder: (context, items) => switch (kind) {
        _Kind.monthly => _monthly(context, items),
        _Kind.savings => _savings(context, items),
        _Kind.yearly => _gap([_yearly(context, items), _YearInReview(items: items)]),
      },
    );
  }

  Widget _monthly(BuildContext context, List<CycleTotals> items) {
    final p = Palette.of(context);
    final today = todayIst();
    final rows = monthRows(items, today, limit: _monthsShown);
    final current = rows.where((r) => r.current).firstOrNull;
    final last = rows.reversed.where((r) => r.counted).firstOrNull;
    final counted = [for (final r in rows) if (r.counted) r];
    final averageSaved = counted.length > 1 ? counted.fold<int>(0, (t, r) => t + r.item.savedPaise) / counted.length : null;
    int? rate(MonthRow r) => r.counted ? savingsRate(r.item.savedPaise, r.incomePaise) : null;
    return _gap([
      const CycleSummaryCard(),
      Insights(cycleInsights(items, today)),
      StatTiles([
        if (current != null)
          StatTile(
            label: '${current.month} so far',
            value: formatPaiseShort(current.spentPaise),
            note: 'Spent of ${formatPaiseShort(current.planPaise)} planned for needs and wants',
            negative: current.spentPaise > current.planPaise,
          ),
        if (last != null)
          StatTile(
            label: 'Saved in ${last.month}',
            value: formatPaiseShort(last.item.savedPaise),
            note: '${percent(rate(last))} of income · target ${formatPaiseShort(last.item.cycle.savingsPaise)}',
            negative: last.item.savedPaise < 0,
          ),
        if (averageSaved != null)
          StatTile(
            label: 'Average saved over ${counted.length} cycles',
            value: _rupeesRounded(averageSaved),
            negative: averageSaved < 0,
          ),
      ]),
      ColumnChart(
        title: 'By pay cycle',
        subtitle: 'Last ${rows.length} ${rows.length == 1 ? 'cycle' : 'cycles'}, named after the month most of each falls in',
        legend: [
          LegendItem('Needs', p.need),
          LegendItem('Wants', p.want),
          LegendItem('Saved', p.save),
          LegendItem('Needs + wants plan', p.text, marker: true),
        ],
        columns: [
          for (final r in rows)
            ChartColumn(
              label: r.month.split(' ').first,
              strong: r.current,
              segments: [
                ChartSegment(r.item.needsSpentPaise, p.need),
                ChartSegment(r.item.wantsSpentPaise, p.want),
                ChartSegment(r.counted && r.item.savedPaise > 0 ? r.item.savedPaise : 0, p.save),
              ],
              plan: r.planPaise,
              topLabel: formatPaiseCompact(r.spentPaise),
              topNegative: r.spentPaise > r.planPaise,
              detailTitle: '${r.month} · ${formatRange(r.item.cycle.periodStart, r.item.cycle.periodEnd)}',
              detailLines: [
                'Income ${formatPaiseShort(r.incomePaise)}',
                'Needs ${formatPaiseShort(r.item.needsSpentPaise)} of ${formatPaiseShort(r.item.cycle.needsPaise)}',
                'Wants ${formatPaiseShort(r.item.wantsSpentPaise)} of ${formatPaiseShort(r.item.cycle.wantsPaise)}',
                r.counted
                    ? 'Saved ${formatPaiseShort(r.item.savedPaise)} (${percent(rate(r))} of income)'
                    : r.current
                        ? 'Saved: when the cycle ends'
                        : 'Nothing logged',
                if (r.item.investedPaise > 0) 'Invested ${formatPaiseShort(r.item.investedPaise)}',
              ],
            ),
        ],
        note: 'Saved shows once a cycle has ended and has expenses logged. '
            'Investments are savings, so they are not counted as spending.',
      ),
    ]);
  }

  Widget _yearly(BuildContext context, List<CycleTotals> items) {
    final p = Palette.of(context);
    final rows = yearRows(items, todayIst());
    final thisYear = int.parse(todayIst().substring(0, 4));
    return _gap([
      StatTiles([
        for (final r in rows)
          if (r.year == thisYear)
            StatTile(
              label: '${r.year} so far',
              value: formatPaiseShort(r.savedPaise),
              note: r.savedCycles == 0
                  ? 'Saved shows once a cycle with expenses has ended'
                  : 'Saved in ${r.savedCycles} finished ${r.savedCycles == 1 ? 'cycle' : 'cycles'}; '
                      'income ${formatPaiseShort(r.incomePaise)}',
              negative: r.savedPaise < 0,
            ),
      ]),
      ColumnChart(
        title: 'By year',
        subtitle: 'Cycles count in the year they start; saved counts finished cycles with expenses',
        legend: [LegendItem('Needs', p.need), LegendItem('Wants', p.want), LegendItem('Saved', p.save)],
        columns: [
          for (final r in rows)
            ChartColumn(
              label: '${r.year}',
              strong: r.year == thisYear,
              segments: [
                ChartSegment(r.needsPaise, p.need),
                ChartSegment(r.wantsPaise, p.want),
                ChartSegment(r.savedPaise > 0 ? r.savedPaise : 0, p.save),
              ],
              topLabel: formatPaiseCompact(r.savedPaise),
              topNegative: r.savedPaise < 0,
              detailTitle: '${r.year} · ${r.cycles} ${r.cycles == 1 ? 'cycle' : 'cycles'}',
              detailLines: [
                'Income ${formatPaiseShort(r.incomePaise)}',
                'Needs ${formatPaiseShort(r.needsPaise)}',
                'Wants ${formatPaiseShort(r.wantsPaise)}',
                'Saved ${formatPaiseShort(r.savedPaise)}',
                if (r.investedPaise > 0) 'Invested ${formatPaiseShort(r.investedPaise)}',
              ],
            ),
        ],
      ),
    ]);
  }

  Widget _savings(BuildContext context, List<CycleTotals> items) {
    final p = Palette.of(context);
    final today = todayIst();
    final summary = savingsSummary(items, today, openingPaise: openingPaise);
    final rows = summary.rows;
    final current = summary.current;
    final average = rows.isEmpty ? null : summary.totalSavedPaise / rows.length;
    final totalIncome = rows.fold<int>(0, (t, r) => t + incomeOf(r.item.cycle));
    final skipped = summary.skipped;
    return _gap([
      Insights(cycleInsights(items, today)),
      StatTiles([
        if (openingPaise > 0)
          StatTile(
            label: 'Total savings',
            value: formatPaiseShort(summary.totalWithOpeningPaise),
            note: 'Your opening balance of ${formatPaiseShort(openingPaise)} plus what finished cycles saved',
            negative: summary.totalWithOpeningPaise < 0,
          ),
        StatTile(
          label: 'Saved in finished cycles',
          value: formatPaiseShort(summary.totalSavedPaise),
          note: rows.isEmpty
              ? 'Shows up once a cycle with expenses has ended'
              : '${percent(savingsRate(summary.totalSavedPaise, totalIncome))} of income over ${rows.length} '
                  '${rows.length == 1 ? 'cycle' : 'cycles'}',
          negative: summary.totalSavedPaise < 0,
        ),
        if (average != null) StatTile(label: 'Average per cycle', value: _rupeesRounded(average), negative: average < 0),
        StatTile(label: 'Of which invested', value: formatPaiseShort(summary.totalInvestedPaise)),
        if (current != null)
          StatTile(
            label: 'This cycle so far',
            value: formatPaiseShort(current.savedPaise),
            note: 'If you stop spending now; not in the total yet',
            negative: current.savedPaise < 0,
          ),
      ]),
      ColumnChart(
        title: 'Saved per cycle',
        subtitle: rows.isEmpty
            ? null
            : 'Running total ${formatPaiseShort(summary.totalWithOpeningPaise)}${openingPaise > 0 ? ' with your opening balance' : ''}',
        emptyText: 'No finished cycles with expenses yet. Your first one appears here after the current cycle ends.',
        legend: [LegendItem('Saved', p.save), LegendItem('Deficit', p.danger)],
        columns: [
          for (final r in rows)
            ChartColumn(
              label: shortDate(r.item.cycle.periodStart),
              segments: [ChartSegment(r.item.savedPaise, r.item.savedPaise < 0 ? p.danger : p.save)],
              topLabel: formatPaiseCompact(r.item.savedPaise),
              topNegative: r.item.savedPaise < 0,
              detailTitle: formatRange(r.item.cycle.periodStart, r.item.cycle.periodEnd),
              detailLines: [
                'Income ${formatPaiseShort(incomeOf(r.item.cycle))}',
                '${r.item.savedPaise < 0 ? 'Deficit' : 'Saved'} ${formatPaiseShort(r.item.savedPaise.abs())} '
                    '(${percent(savingsRate(r.item.savedPaise, incomeOf(r.item.cycle)))} of income)',
                'Running total ${formatPaiseShort(r.runningPaise)}',
                if (r.item.investedPaise > 0) 'Invested ${formatPaiseShort(r.item.investedPaise)}',
              ],
            ),
        ],
        note: skipped > 0
            ? '$skipped finished ${skipped == 1 ? 'cycle has' : 'cycles have'} no expenses logged, so '
                '${skipped == 1 ? 'it is' : 'they are'} left out instead of counting the whole salary as saved.'
            : null,
      ),
    ]);
  }
}

class _YearInReview extends ConsumerStatefulWidget {
  const _YearInReview({required this.items});

  final List<CycleTotals> items;

  @override
  ConsumerState<_YearInReview> createState() => _YearInReviewState();
}

class _YearInReviewState extends ConsumerState<_YearInReview> {
  late final ({List<int> years, int initial}) _choice = reviewYears(widget.items, todayIst());
  late int _year = _choice.initial;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(child: Text('Year in review', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              if (_choice.years.length > 1)
                DropdownButton<int>(
                  value: _year,
                  underline: const SizedBox.shrink(),
                  items: [for (final y in _choice.years) DropdownMenuItem(value: y, child: Text('$y'))],
                  onChanged: (y) => setState(() => _year = y ?? _year),
                ),
            ],
          ),
          _Loader<CategoryTrendsData>(
            key: ValueKey(_year),
            load: () => ref.read(repositoryProvider).year(_year),
            builder: (context, data) {
              final review = yearReview(widget.items, data.rows, _year, todayIst());
              if (review == null) return Text('No pay cycles started in $_year.', style: TextStyle(color: p.muted));
              final top = review.categories.take(5).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '${review.complete ? '' : 'So far: '}${review.cycles} pay ${review.cycles == 1 ? 'cycle' : 'cycles'}, '
                    '${formatRange(review.from, review.to)}',
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 12),
                  StatTiles([
                    StatTile(label: 'Income', value: formatPaiseShort(review.incomePaise), note: 'Salary and bonuses'),
                    StatTile(
                      label: 'Spent',
                      value: formatPaiseShort(review.needsPaise + review.wantsPaise),
                      note: 'Needs ${formatPaiseShort(review.needsPaise)} · wants ${formatPaiseShort(review.wantsPaise)}',
                    ),
                    StatTile(
                      label: 'Saved',
                      value: review.savingsRatePct == null ? '–' : formatPaiseShort(review.savedPaise),
                      note: review.savingsRatePct == null
                          ? 'Shows once a cycle with expenses has ended'
                          : '${review.savingsRatePct}% of income in ${review.savedCycles} finished '
                              '${review.savedCycles == 1 ? 'cycle' : 'cycles'}',
                      negative: review.savedPaise < 0,
                    ),
                    StatTile(label: 'Invested', value: formatPaiseShort(review.investedPaise), note: 'Part of what you saved'),
                  ]),
                  const SizedBox(height: 12),
                  for (final line in yearReviewLines(review))
                    Padding(padding: const EdgeInsets.symmetric(vertical: 3), child: Text('• $line')),
                  if (top.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text('Where it went in $_year', style: const TextStyle(fontWeight: FontWeight.w700)),
                    CategoryBars(
                      totalPaise: review.categoriesTotalPaise,
                      rows: [
                        for (final c in top)
                          CategoryBar(
                            name: c.name,
                            type: c.type,
                            amountPaise: c.spentPaise,
                            path: categoryExpensesPath(
                              categoryId: c.categoryId,
                              type: c.type,
                              splitByType: c.splitByType,
                              from: review.from,
                              to: review.to,
                            ),
                          ),
                      ],
                    ),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------- categories

class _CategoryReport extends ConsumerWidget {
  const _CategoryReport({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    return _Loader<CategoryTrendsData>(
      load: () => ref.read(repositoryProvider).categoryTrends(count: _trendCycles),
      builder: (context, data) {
        final today = todayIst();
        final summary = categoryTrends(data, today);
        final cycles = summary.cycles;
        final categories = summary.categories;
        String month(int i) => cycleMonth(cycles[i].periodStart, cycles[i].periodEnd);
        final top = categories.take(_topCategories).toList();
        final rest = categories.skip(_topCategories).toList();
        final colors = [p.need, p.want, const Color(0xFF8B5CF6), const Color(0xFFF59E0B)];
        // One cycle as bars: the last finished one against the cycle before (or this one so far).
        final shown = summary.lastIndex >= 0 ? summary.lastIndex : summary.currentIndex;
        final compared = summary.lastIndex >= 0 ? summary.beforeIndex : -1;
        final finished = [for (var i = 0; i < cycles.length; i++) if (i != summary.currentIndex) i];

        return _gap([
          Insights(categoryInsights(summary)),
          if (shown >= 0 && categories.isNotEmpty)
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${month(shown)}${shown == summary.currentIndex ? ' so far' : ''}',
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                  Text('Needs and wants by category. Tap one to see its expenses.',
                      style: TextStyle(color: p.muted, fontSize: 13)),
                  const SizedBox(height: 8),
                  CategoryBars(
                    compareLabel: compared >= 0 ? 'vs ${month(compared)}' : '',
                    rows: [
                      for (final c in [for (final c in categories) if (c.perCycle[shown] > 0) c]
                        ..sort((a, b) => b.perCycle[shown].compareTo(a.perCycle[shown])))
                        CategoryBar(
                          name: c.archived ? '${c.name} (archived)' : c.name,
                          type: c.type,
                          amountPaise: c.perCycle[shown],
                          comparePaise: compared >= 0 ? c.perCycle[compared] : null,
                          path: categoryExpensesPath(
                            categoryId: c.categoryId,
                            type: c.type,
                            splitByType: c.splitByType,
                            from: cycles[shown].periodStart,
                            to: cycles[shown].periodEnd.compareTo(today) < 0 ? cycles[shown].periodEnd : today,
                          ),
                        ),
                    ],
                  ),
                  if (finished.length > 1) ...[
                    const Divider(height: 24),
                    Text('Average of ${finished.length} finished cycles', style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 6),
                    for (final c in categories.take(8))
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 3),
                        child: Row(
                          children: [
                            Expanded(child: Text(c.name, overflow: TextOverflow.ellipsis)),
                            Text(_rupeesRounded(finished.fold<int>(0, (t, i) => t + c.perCycle[i]) / finished.length)),
                          ],
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ColumnChart(
            title: 'Where the money goes',
            subtitle: 'Needs and wants by category, last ${cycles.length} ${cycles.length == 1 ? 'cycle' : 'cycles'}',
            emptyText: 'No spending logged in these cycles yet.',
            legend: [
              for (var k = 0; k < top.length; k++) LegendItem(top[k].name, colors[k]),
              if (rest.isNotEmpty) LegendItem('${rest.length} more', p.muted),
            ],
            columns: categories.isEmpty
                ? const []
                : [
                    for (var i = 0; i < cycles.length; i++)
                      () {
                        final restPaise = rest.fold<int>(0, (t, c) => t + c.perCycle[i]);
                        final total = categories.fold<int>(0, (t, c) => t + c.perCycle[i]);
                        return ChartColumn(
                          label: month(i).split(' ').first,
                          strong: i == summary.currentIndex,
                          segments: [
                            for (var k = 0; k < top.length; k++) ChartSegment(top[k].perCycle[i], colors[k]),
                            ChartSegment(restPaise, p.muted),
                          ],
                          topLabel: formatPaiseCompact(total),
                          detailTitle: '${month(i)}${i == summary.currentIndex ? ' so far' : ''}',
                          detailLines: [
                            for (final c in top)
                              if (c.perCycle[i] > 0) '${c.name} ${formatPaiseShort(c.perCycle[i])}',
                            if (restPaise > 0) 'Other categories ${formatPaiseShort(restPaise)}',
                            'Total ${formatPaiseShort(total)}',
                          ],
                        );
                      }(),
                  ],
            note: 'Each cycle is named after the month most of it falls in. Investments are savings, so they are left out.',
          ),
        ]);
      },
    );
  }
}

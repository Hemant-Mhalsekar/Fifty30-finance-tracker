import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/report_facts.dart';
import '../../core/reports.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';
import '../../widgets/appear.dart';
import '../../widgets/card_header.dart';
import '../../widgets/category_bars.dart';
import '../../widgets/column_chart.dart';
import '../../widgets/cycle_summary_card.dart';
import '../../widgets/ask_sheet.dart';
import '../../widgets/donut.dart';
import '../../widgets/meter.dart';
import '../../widgets/month_line_chart.dart';
import '../../widgets/spend_trend.dart';

enum ReportView { cycle, trends, savings }

enum TrendBy { weeks, cycles, categories, years }

const _weeks = 8;
const _trendCycles = 6;
const _monthsShown = 12;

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

  bool _sharing = false;

  // This pay cycle on one A4 page, handed to Android's share menu (save to Files, WhatsApp, Gmail...).
  Future<void> _sharePdf() async {
    setState(() => _sharing = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await ref.read(repositoryProvider).reportPdf();
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'application/pdf')],
        fileNameOverrides: ['fifty30-report-${todayIst()}.pdf'],
        subject: 'Fifty30 report',
      ));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on Object {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't open the share menu. Try again.")));
    } finally {
      if (mounted) setState(() => _sharing = false);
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
            Row(
              children: [
                Expanded(child: Text('Reports', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
                IconButton(
                  tooltip: 'Share this cycle as a PDF',
                  onPressed: _sharing ? null : _sharePdf,
                  icon: _sharing
                      ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.picture_as_pdf_outlined),
                ),
              ],
            ),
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
    return _Loader<_Overview>(
      load: () async {
        final current = await repo.currentReport();
        CycleReport? previous;
        try {
          previous = await repo.reportFor(addDays(current.cycle.periodStart, -1));
        } on ApiException catch (e) {
          // A brand-new account has no earlier cycle; that only removes the comparisons.
          if (e.status != 404) rethrow;
        }
        // The rest only adds detail: a failure there leaves it out instead of failing the page.
        final today = todayIst();
        final to = current.cycle.periodEnd.compareTo(today) < 0 ? current.cycle.periodEnd : today;
        final results = await Future.wait<Object?>([
          repo.weekly(weeks: _weeks).then<Object?>((w) => w, onError: (_) => null),
          repo.recurring().then<Object?>((r) => r, onError: (_) => <RecurringExpense>[]),
          repo.allExpenses(current.cycle.periodStart, to).then<Object?>((e) => e, onError: (_) => <Expense>[]),
        ]);
        return _Overview(
          current: current,
          previous: previous,
          weekly: results[0] as WeeklyData?,
          recurring: results[1] as List<RecurringExpense>,
          expenses: results[2] as List<Expense>,
        );
      },
      builder: (context, data) => _page(context, data),
    );
  }

  Widget _page(BuildContext context, _Overview data) {
    final current = data.current;
    final weekly = data.weekly;
    final lines = highlightLines(
      current,
      weekly == null ? null : weekComparison(weekly),
      weekly == null ? const [] : byWeekday(weekly),
      weekly == null ? 0 : daysCovered(weekly),
      data.expenses,
    );
    final statement = _statement(context, current, data.previous);
    return _gap([
      _Headline(data: data),
      _Highlights(lines: lines, chances: savingChances(current, data.recurring, data.expenses)),
      const _AskCard(),
      _WhereItWent(current: current),
      _PlanRings(current: current, expenses: data.expenses),
      SpendTrendCard(report: current, today: todayIst(), upFrontPaise: oneOffs(current, data.expenses)),
      _SavingChancesCard(chances: savingChances(current, data.recurring, data.expenses)),
      _TopExpensesCard(data: data),
      if (paymentBreakdown(data.expenses).isNotEmpty) _HowYouPaidCard(rows: paymentBreakdown(data.expenses)),
      if (weekly != null) _WeekdaysCard(weekly: weekly),
      ...statement,
    ]);
  }

  List<Widget> _statement(BuildContext context, CycleReport current, CycleReport? previous) {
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

    final compare = previous != null && previous.needs.spentPaise + previous.wants.spentPaise > 0 && shares.isNotEmpty;
    return [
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
      if (compare)
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Compared with $previousMonth', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text('This cycle so far against all of $previousMonth. Tap one to see its expenses.',
                style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 8),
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
    ];
  }
}

class _Overview {
  const _Overview({
    required this.current,
    required this.previous,
    required this.weekly,
    required this.recurring,
    required this.expenses,
  });

  final CycleReport current;
  final CycleReport? previous;
  final WeeklyData? weekly;
  final List<RecurringExpense> recurring;
  final List<Expense> expenses;
}

// The same title as CardHeader's.
TextStyle get _cardTitle => CardHeader.titleStyle;

Widget _smallLabel(Palette p, String text) => Text(text.toUpperCase(),
    style: TextStyle(color: p.muted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5));

class _Headline extends StatelessWidget {
  const _Headline({required this.data});

  final _Overview data;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final current = data.current;
    final pr = projection(current, data.expenses);
    final weekly = data.weekly;
    final week = weekly == null ? null : weekComparison(weekly);
    final pace = samePointLastCycle(current, data.previous, Spending.both);
    final projected = pr.projectedPaise;
    final over = projected != null && projected > pr.planPaise;
    final month = cycleMonth(current.cycle.periodStart, current.cycle.periodEnd);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _smallLabel(p, '$month cycle · day ${pr.day} of ${pr.totalDays}'),
          const SizedBox(height: 4),
          Text.rich(TextSpan(children: [
            TextSpan(
                text: formatPaiseShort(pr.spentPaise), style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
            TextSpan(text: '  spent on needs and wants', style: TextStyle(color: p.muted)),
          ])),
          if (projected != null && pr.day < pr.totalDays) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(color: over ? p.dangerSoft : p.saveSoft, borderRadius: BorderRadius.circular(12)),
              child: Text(
                'At this pace about ${formatPaiseShort(projected)} by ${formatDate(current.cycle.periodEnd)}'
                '${over ? ', ${formatPaiseShort(projected - pr.planPaise)} over your ${formatPaiseShort(pr.planPaise)} plan.' : ', within your ${formatPaiseShort(pr.planPaise)} plan.'}'
                '${oneOffs(current, data.expenses) > 0 ? ' Big one-off payments, like rent, are counted once.' : ''}',
                style: TextStyle(color: over ? p.danger : p.saveText),
              ),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (week != null)
                _change(p, 'This week', week.thisWeekPaise, week.sameDaysLastWeekPaise, week.pct, 'the same days last week'),
              if (pace != null && pace.thenPaise > 0)
                _change(p, 'This cycle', pace.nowPaise, pace.thenPaise, pace.pct, 'day ${pace.day} last cycle'),
              if (week != null) _change(p, 'Last week', week.lastWeekPaise, null, null, null),
            ],
          ),
        ],
      ),
    );
  }

  Widget _change(Palette p, String label, int now, int? then, int? pct, String? against) {
    return Container(
      constraints: const BoxConstraints(minWidth: 140),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _smallLabel(p, label),
          Text(formatPaiseShort(now), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          if (then != null)
            Text(
              pct == null
                  ? 'Nothing by $against'
                  : pct == 0
                      ? 'Same as $against'
                      : '${pct > 0 ? '▲' : '▼'} ${pct.abs()}% vs $against',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: pct == null || pct == 0 ? p.muted : (pct > 0 ? p.wantText : p.saveText)),
            ),
        ],
      ),
    );
  }
}

/// Fifty30's own sentences straight away; the AI's friendlier wording replaces them when it comes back
/// (it only rewords: an answer with a number that isn't in these sentences is thrown away).
class _Highlights extends ConsumerStatefulWidget {
  const _Highlights({required this.lines, required this.chances});

  final List<String> lines;
  final List<SavingChance> chances;

  @override
  ConsumerState<_Highlights> createState() => _HighlightsState();
}

class _HighlightsState extends ConsumerState<_Highlights> {
  List<String>? _worded;

  @override
  void initState() {
    super.initState();
    final facts = [...widget.lines, for (final c in widget.chances) '${c.title}. ${c.detail}'].take(10).toList();
    if (facts.isEmpty) return;
    ref.read(repositoryProvider).reportInsights(facts).then((r) {
      if (mounted && r.usedAi && r.lines.isNotEmpty) setState(() => _worded = r.lines);
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final shown = _worded ?? widget.lines;
    if (shown.isEmpty) return const SizedBox.shrink();
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_worded != null) ...[
            Row(children: [
              Icon(Icons.auto_awesome, size: 16, color: p.muted),
              const SizedBox(width: 6),
              Text("Worded by AI from Fifty30's own figures",
                  style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600)),
            ]),
            const SizedBox(height: 8),
          ],
          for (final line in shown)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('•  '),
                  Expanded(child: Text(line)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _WhereItWent extends StatefulWidget {
  const _WhereItWent({required this.current});

  final CycleReport current;

  @override
  State<_WhereItWent> createState() => _WhereItWentState();
}

class _WhereItWentState extends State<_WhereItWent> {
  // null: all spending.
  BudgetType? _kind;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final current = widget.current;
    final shares = categoryShares(current, null);
    final colors = sliceColors(context);
    // Colours follow the category's rank in all spending, so it keeps its colour whichever group is shown.
    Color colorOf(int rank) => rank < 5 ? colors[rank] : colors.last;
    final all = shares.fold<int>(0, (t, s) => t + s.spentPaise);
    final shown = [
      for (var i = 0; i < shares.length; i++)
        if (_kind == null || shares[i].type == _kind) (share: shares[i], color: colorOf(i)),
    ];
    final total = shown.fold<int>(0, (t, s) => t + s.share.spentPaise);
    final today = todayIst();
    final to = current.cycle.periodEnd.compareTo(today) < 0 ? current.cycle.periodEnd : today;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Where it went', style: _cardTitle),
          Text('Tap a category to see its expenses.', style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 10),
          SegmentedButton<BudgetType?>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: null, label: Text('All')),
              ButtonSegment(value: BudgetType.need, label: Text('Needs')),
              ButtonSegment(value: BudgetType.want, label: Text('Wants')),
            ],
            selected: {_kind},
            onSelectionChanged: (v) => setState(() => _kind = v.first),
          ),
          const SizedBox(height: 14),
          if (shown.isEmpty)
            Text(
              all == 0
                  ? 'Nothing spent on needs or wants yet this cycle.'
                  : 'No ${_kind == BudgetType.need ? 'needs' : 'wants'} yet this cycle.',
              style: TextStyle(color: p.muted),
            )
          else ...[
            Center(
              child: Donut(
                key: ValueKey(_kind),
                slices: [for (final s in shown) (value: s.share.spentPaise, color: s.color)],
                center: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_kind == null ? 'Spent' : _kind!.label, style: TextStyle(color: p.muted, fontSize: 12)),
                    Text(formatPaiseCompact(total), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 20)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            for (final s in shown)
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => context.go(categoryExpensesPath(
                  categoryId: s.share.categoryId,
                  type: s.share.type,
                  splitByType: s.share.splitByType,
                  from: current.cycle.periodStart,
                  to: to,
                )),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                  child: Row(
                    children: [
                      Container(
                          width: 10, height: 10, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.share.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                            Text('${all > 0 ? (s.share.spentPaise * 100 / all).round() : 0}% of the total',
                                style: TextStyle(color: p.muted, fontSize: 12)),
                          ],
                        ),
                      ),
                      Text(formatPaiseShort(s.share.spentPaise), style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _PlanRings extends StatelessWidget {
  const _PlanRings({required this.current, required this.expenses});

  final CycleReport current;
  final List<Expense> expenses;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final pr = projection(current, expenses);
    final saving = pr.projectedSavedPaise ?? current.savedPaise;
    final needs = current.needs;
    final wants = current.wants;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your plan so far', style: _cardTitle),
          Text('Day ${pr.day} of ${pr.totalDays}: ${(pr.day * 100 / pr.totalDays).round()}% of the cycle has gone.',
              style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _ring(p, 'Needs', needs.spentPaise, needs.allocatedPaise,
                  '${formatPaiseShort(needs.spentPaise)} of ${formatPaiseShort(needs.allocatedPaise)}', p.need, needs.overspent),
              _ring(p, 'Wants', wants.spentPaise, wants.allocatedPaise,
                  '${formatPaiseShort(wants.spentPaise)} of ${formatPaiseShort(wants.allocatedPaise)}', p.want, wants.overspent),
              _ring(
                  p,
                  pr.projectedSavedPaise != null ? 'Savings, likely' : 'Savings',
                  saving < 0 ? 0 : saving,
                  current.plannedSavingsPaise,
                  '${formatPaiseShort(saving)} of ${formatPaiseShort(current.plannedSavingsPaise)} target',
                  p.save,
                  saving < 0),
            ],
          ),
        ],
      ),
    );
  }

  Widget _ring(Palette p, String label, int used, int of, String note, Color color, bool over) {
    final pct = of > 0 ? (used * 100 / of).round() : 0;
    return Expanded(
      child: Semantics(
        label: '$label: $pct% $note',
        excludeSemantics: true,
        child: Column(
          children: [
            SizedBox(
              width: 72,
              height: 72,
              child: FillIn(
                builder: (context, t) => Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: (pct.clamp(0, 100) / 100) * t,
                        strokeWidth: 7,
                        backgroundColor: p.track,
                        color: over ? p.danger : color,
                        strokeCap: StrokeCap.round,
                      ),
                    ),
                    Text('$pct%', style: const TextStyle(fontWeight: FontWeight.w800)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 6),
            Text(label, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w700)),
            Text(note, textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

class _SavingChancesCard extends StatelessWidget {
  const _SavingChancesCard({required this.chances});

  final List<SavingChance> chances;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Where you can save', style: _cardTitle),
          const SizedBox(height: 10),
          if (chances.isEmpty)
            Text('Nothing stands out: your wants are on plan and none are bought very often.',
                style: TextStyle(color: p.muted))
          else
            for (final c in chances)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: Text(c.title, style: const TextStyle(fontWeight: FontWeight.w700))),
                        const SizedBox(width: 8),
                        Text('keep ~${formatPaiseShort(c.savesPaise)}',
                            style: TextStyle(color: p.saveText, fontWeight: FontWeight.w700, fontSize: 13)),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(c.detail, style: TextStyle(color: p.muted, fontSize: 13)),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

class _TopExpensesCard extends StatelessWidget {
  const _TopExpensesCard({required this.data});

  final _Overview data;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final top = topExpenses(data.expenses);
    final names = {for (final c in data.current.categories) c.categoryId: c.name};
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Biggest expenses', style: _cardTitle),
          const SizedBox(height: 10),
          if (top.isEmpty)
            Text('None yet this cycle.', style: TextStyle(color: p.muted))
          else
            for (final e in top)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(e.description.isEmpty ? (names[e.categoryId] ?? 'Expense') : e.description,
                              maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                          Text('${names[e.categoryId] ?? ''} · ${shortDate(e.expenseDate)}',
                              style: TextStyle(color: p.muted, fontSize: 12)),
                        ],
                      ),
                    ),
                    Text(formatPaiseShort(e.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

/// Needs and wants this cycle by how they were paid; only once some expense says.
class _HowYouPaidCard extends StatelessWidget {
  const _HowYouPaidCard({required this.rows});

  final List<PaymentShare> rows;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final max = rows.fold<int>(1, (m, r) => r.totalPaise > m ? r.totalPaise : m);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'How you paid', subtitle: 'Needs and wants this cycle'),
          for (final r in rows)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(r.method?.label ?? 'Not set', style: const TextStyle(fontWeight: FontWeight.w600)),
                    ),
                    Text('${formatPaiseShort(r.totalPaise)}  ${r.sharePct}%',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 4),
                  Meter(parts: [(share: r.totalPaise / max, color: r.method == null ? p.muted : p.need)]),
                  const SizedBox(height: 2),
                  Text('${r.count} ${r.count == 1 ? 'expense' : 'expenses'}', style: TextStyle(color: p.muted, fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _WeekdaysCard extends StatelessWidget {
  const _WeekdaysCard({required this.weekly});

  final WeeklyData weekly;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final rows = byWeekday(weekly);
    final covered = daysCovered(weekly);
    final max = rows.fold<int>(1, (m, r) => r.averagePaise > m ? r.averagePaise : m);
    final top = rows.reduce((a, b) => b.averagePaise > a.averagePaise ? b : a);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('By day of the week', style: _cardTitle),
          Text('Average needs and wants a day, last $covered ${covered == 1 ? 'day' : 'days'}',
              style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 12),
          if (covered < 7)
            Text('Shows once you have logged for a week.', style: TextStyle(color: p.muted))
          else
            Semantics(
              label: [for (final r in rows) '${r.day} about ${formatPaiseShort(r.averagePaise)}'].join(', '),
              excludeSemantics: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (final r in rows)
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 3),
                        child: Column(
                          children: [
                            Container(
                              height: 110,
                              alignment: Alignment.bottomCenter,
                              decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(8)),
                              child: FillIn(
                                builder: (context, t) => FractionallySizedBox(
                                  heightFactor: r.averagePaise / max * t,
                                  widthFactor: 1,
                                  child: Container(
                                    decoration: BoxDecoration(
                                      color: r == top && r.averagePaise > 0 ? p.want : p.want.withValues(alpha: 0.5),
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(r.day, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 12)),
                            Text(formatPaiseCompact(r.averagePaise), style: TextStyle(color: p.muted, fontSize: 10)),
                          ],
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
        // Weeks before the first expense was logged say nothing, and would show as ₹0.
        final first = firstLogged(data);
        final rows = [
          for (final r in weekRows(data))
            if (r.current || (first != null && r.end.compareTo(first) >= 0)) r,
        ];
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
        _Kind.savings => _gap([const _SavingsNow(), _savings(context, items)]),
        _Kind.yearly => _gap([_yearly(context, items), _YearInReview(items: items)]),
      },
    );
  }

  // Month by month: tiles, a line of spending against the plan, saved each month, a category heatmap,
  // what changed, and every month in a list. Same as the website.
  Widget _monthly(BuildContext context, List<CycleTotals> items) {
    final p = Palette.of(context);
    final today = todayIst();
    // Cycles before the first one with expenses are from before you started logging: leave them out.
    final all = monthRows(items, today, limit: _monthsShown);
    final start = all.indexWhere((r) => r.current || r.item.expenseCount > 0);
    final rows = start > 0 ? all.sublist(start) : all;
    final current = rows.where((r) => r.current).firstOrNull;
    final finished = [for (final r in rows) if (r.counted) r];
    final last = finished.isEmpty ? null : finished.last;
    final beforeLast = finished.length < 2 ? null : finished[finished.length - 2];
    final averageSpent =
        finished.length > 1 ? finished.fold<int>(0, (t, r) => t + r.spentPaise) / finished.length : null;
    final averageSaved =
        finished.length > 1 ? finished.fold<int>(0, (t, r) => t + r.item.savedPaise) / finished.length : null;
    int? rate(MonthRow r) => r.counted ? savingsRate(r.item.savedPaise, r.incomePaise) : null;
    String short(MonthRow r) => r.month.split(' ').first;
    final lastChange = last != null && beforeLast != null ? changePct(last.spentPaise, beforeLast.spentPaise) : null;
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
            label: 'Spent in ${last.month}',
            value: formatPaiseShort(last.spentPaise),
            note: beforeLast != null && lastChange != null
                ? '${lastChange == 0 ? '' : lastChange > 0 ? '▲ ' : '▼ '}${lastChange.abs()}% '
                    '${lastChange >= 0 ? 'more' : 'less'} than ${beforeLast.month}'
                : 'Of ${formatPaiseShort(last.planPaise)} planned',
          ),
        if (last != null)
          StatTile(
            label: 'Saved in ${last.month}',
            value: formatPaiseShort(last.item.savedPaise),
            note: '${percent(rate(last))} of income · target ${formatPaiseShort(last.item.cycle.savingsPaise)}',
            negative: last.item.savedPaise < 0,
          ),
        if (averageSpent != null && averageSaved != null)
          StatTile(
            label: 'Average of ${finished.length} months',
            value: _rupeesRounded(averageSpent),
            note: 'Spent a month; saved ${_rupeesRounded(averageSaved)}',
          ),
      ]),
      if (rows.length < 2)
        _notYet(
          context,
          'Spending month by month',
          current == null
              ? 'Shows once you have two months of spending.'
              : 'Shows once you have two months of spending. ${current.month} so far: '
                  '${formatPaiseShort(current.spentPaise)} of ${formatPaiseShort(current.planPaise)} planned.',
        )
      else
      MonthLineChart(
        points: [
          for (final r in rows)
            MonthPoint(
              label: short(r),
              spentPaise: r.spentPaise,
              planPaise: r.planPaise,
              current: r.current,
              detail: '${r.month}${r.current ? ' so far' : ''}: spent ${formatPaiseShort(r.spentPaise)} of '
                  '${formatPaiseShort(r.planPaise)} (needs ${formatPaiseShort(r.item.needsSpentPaise)}, '
                  'wants ${formatPaiseShort(r.item.wantsSpentPaise)})'
                  '${r.counted ? '. Saved ${formatPaiseShort(r.item.savedPaise)} (${percent(rate(r))}).' : '.'}',
            ),
        ],
      ),
      ColumnChart(
        title: 'Saved each month',
        subtitle: 'Finished months; red is a deficit',
        emptyText: 'Shows once a month with expenses has ended.',
        legend: [LegendItem('Saved', p.save), LegendItem('Deficit', p.danger)],
        columns: [
          for (final r in finished)
            ChartColumn(
              label: short(r),
              segments: [ChartSegment(r.item.savedPaise, r.item.savedPaise < 0 ? p.danger : p.save)],
              topLabel: percent(rate(r)),
              topNegative: r.item.savedPaise < 0,
              detailTitle: '${r.month} · ${formatRange(r.item.cycle.periodStart, r.item.cycle.periodEnd)}',
              detailLines: [
                '${r.item.savedPaise < 0 ? 'Deficit' : 'Saved'} ${formatPaiseShort(r.item.savedPaise.abs())}',
                '${percent(rate(r))} of ${formatPaiseShort(r.incomePaise)} income',
                'Target ${formatPaiseShort(r.item.cycle.savingsPaise)}',
                if (r.item.investedPaise > 0) 'Invested ${formatPaiseShort(r.item.investedPaise)}',
              ],
            ),
        ],
        note: "The percentage above each bar is how much of that month's income you kept.",
      ),
      const _CategoryMonths(),
      _monthList(context, rows, rate),
    ]);
  }

  Widget _monthList(BuildContext context, List<MonthRow> rows, int? Function(MonthRow) rate) {
    final p = Palette.of(context);
    final newest = rows.reversed.toList();
    final head = TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('Every month', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 10),
          Row(children: [
            Expanded(flex: 4, child: Text('Month', style: head)),
            Expanded(flex: 3, child: Text('Spent', textAlign: TextAlign.right, style: head)),
            Expanded(flex: 3, child: Text('vs before', textAlign: TextAlign.right, style: head)),
            Expanded(flex: 3, child: Text('Saved', textAlign: TextAlign.right, style: head)),
          ]),
          for (var k = 0; k < newest.length; k++)
            () {
              final r = newest[k];
              final before = k + 1 < newest.length ? newest[k + 1] : null;
              final change = before == null || r.current ? null : changePct(r.spentPaise, before.spentPaise);
              return Container(
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
                decoration: BoxDecoration(
                  color: r.current ? p.surface2 : null,
                  border: Border(bottom: BorderSide(color: p.border)),
                ),
                child: Row(children: [
                  Expanded(
                    flex: 4,
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: r.month, style: const TextStyle(fontWeight: FontWeight.w600)),
                      if (r.current) TextSpan(text: ' so far', style: TextStyle(color: p.muted, fontSize: 12)),
                    ])),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(formatPaiseShort(r.spentPaise),
                        textAlign: TextAlign.right,
                        style: TextStyle(
                            fontWeight: FontWeight.w700, color: r.spentPaise > r.planPaise ? p.danger : null)),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      change == null ? '–' : '${change == 0 ? '' : change > 0 ? '▲ ' : '▼ '}${change.abs()}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: change == null || change == 0 ? p.muted : (change > 0 ? p.danger : p.saveText)),
                    ),
                  ),
                  Expanded(
                    flex: 3,
                    child: Text(
                      r.counted ? '${formatPaiseCompact(r.item.savedPaise)} ${percent(rate(r))}' : '–',
                      textAlign: TextAlign.right,
                      style: TextStyle(fontSize: 13, color: r.counted && r.item.savedPaise < 0 ? p.danger : null),
                    ),
                  ),
                ]),
              );
            }(),
        ],
      ),
    );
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
        subtitle: 'Needs and wants spent; cycles count in the year they start',
        legend: [LegendItem('Needs', p.need), LegendItem('Wants', p.want)],
        columns: [
          for (final r in rows)
            ChartColumn(
              label: '${r.year}',
              strong: r.year == thisYear,
              segments: [
                ChartSegment(r.needsPaise, p.need),
                ChartSegment(r.wantsPaise, p.want),
              ],
              // Spent, like the bar under it; saved is in the tile and the details.
              topLabel: formatPaiseCompact(r.needsPaise + r.wantsPaise),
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
        if (rows.isNotEmpty)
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
        if (rows.isNotEmpty) StatTile(label: 'Of which invested', value: formatPaiseShort(summary.totalInvestedPaise)),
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
        int spentIn(int i) => i >= 0 ? categories.fold<int>(0, (t, c) => t + c.perCycle[i]) : 0;
        // One cycle as bars, side by side with the cycle before: the last finished one (or this one so
        // far, when the last finished one had nothing logged because it was before you started).
        final last = summary.lastIndex;
        final shown = last >= 0 && spentIn(last) > 0 ? last : summary.currentIndex;
        final compared = shown == last && spentIn(summary.beforeIndex) > 0 ? summary.beforeIndex : -1;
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
        ]);
      },
    );
  }
}

/// The cycle under way: what it is likely to save, what that adds up to over a year, how much of it is
/// invested, and whether it covers the goals.
class _SavingsNow extends ConsumerWidget {
  const _SavingsNow();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(repositoryProvider);
    return _Loader<({CycleReport current, List<Expense> expenses, GoalsOverview? goals})>(
      load: () async {
        final current = await repo.currentReport();
        final today = todayIst();
        final to = current.cycle.periodEnd.compareTo(today) < 0 ? current.cycle.periodEnd : today;
        final results = await Future.wait<Object?>([
          repo.allExpenses(current.cycle.periodStart, to).then<Object?>((e) => e, onError: (_) => <Expense>[]),
          repo.goals().then<Object?>((g) => g, onError: (_) => null),
        ]);
        return (current: current, expenses: results[0] as List<Expense>, goals: results[1] as GoalsOverview?);
      },
      builder: (context, data) => _body(context, data.current, data.expenses, data.goals),
    );
  }

  Widget _body(BuildContext context, CycleReport current, List<Expense> expenses, GoalsOverview? goals) {
    final p = Palette.of(context);
    final pr = projection(current, expenses);
    final target = current.plannedSavingsPaise;
    final likely = pr.projectedSavedPaise;
    final soFar = current.savedPaise;
    final invested = current.investedPaise;
    int rate(int paise) => pr.incomePaise > 0 ? (paise * 100 / pr.incomePaise).round() : 0;
    final month = cycleMonth(current.cycle.periodStart, current.cycle.periodEnd);
    final goalNeed =
        goals != null && goals.goals.any((g) => g.status == GoalStatus.active) ? goals.perCyclePaise : null;
    Widget tile(String label, String value, String note) => Container(
          constraints: const BoxConstraints(minWidth: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _smallLabel(p, label),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              Text(note, style: TextStyle(color: p.muted, fontSize: 12)),
            ],
          ),
        );
    return _gap([
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _smallLabel(p, 'This cycle so far · $month'),
            const SizedBox(height: 4),
            Text.rich(TextSpan(children: [
              TextSpan(
                  text: formatPaiseShort(likely ?? soFar),
                  style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
              TextSpan(
                  text: likely != null
                      ? '  likely saved by ${formatDate(current.cycle.periodEnd)}'
                      : '  left if you stop spending now',
                  style: TextStyle(color: p.muted)),
            ])),
            if (likely != null) ...[
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                    color: likely >= target ? p.saveSoft : p.dangerSoft, borderRadius: BorderRadius.circular(12)),
                child: Text(
                  '${rate(likely)}% of your income. '
                  '${likely >= target ? 'That beats your ${formatPaiseShort(target)} target by ${formatPaiseShort(likely - target)}.' : '${formatPaiseShort(target - likely)} short of your ${formatPaiseShort(target)} target: spend about ${formatPaiseShort(((target - likely) / (current.daysRemaining + 1) / 100).ceil() * 100)} less a day to reach it.'}',
                  style: TextStyle(color: likely >= target ? p.saveText : p.danger),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                tile('If you stop spending now', formatPaiseShort(soFar), 'Not counted in the totals until the cycle ends'),
                if (likely != null)
                  tile('A year at this pace', formatPaiseShort((likely * 12 / 100000).round() * 100000),
                      'If every cycle went like this one'),
                tile(
                  'Invested this cycle',
                  formatPaiseShort(invested),
                  invested > 0 && soFar > 0
                      ? "${(invested * 100 / soFar).round()}% of what you've kept so far"
                      : 'Log an investment to see it here',
                ),
              ],
            ),
          ],
        ),
      ),
      if (goalNeed != null)
        AppCard(
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'Your goals need ${formatPaiseShort(goalNeed)} a cycle.'
                  '${likely == null ? '' : likely >= goalNeed ? " This cycle's likely saving covers it, with ${formatPaiseShort(likely - goalNeed)} to spare." : " This cycle's likely saving covers ${(likely * 100 / goalNeed).round().clamp(0, 100)}% of it."}',
                ),
              ),
              const SizedBox(width: 8),
              TextButton(onPressed: () => context.push('/goals'), child: const Text('See goals')),
            ],
          ),
        ),
    ]);
  }
}

/// Ask Fifty30 from Reports: the same sheet as on Expenses; "Show these expenses" opens the list.
class _AskCard extends StatelessWidget {
  const _AskCard();

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
      child: Row(
        children: [
          Icon(Icons.auto_awesome, color: p.muted),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Ask Fifty30', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                Text('"Where did my money go last month?"', style: TextStyle(color: p.muted, fontSize: 13)),
              ],
            ),
          ),
          FilledButton.tonal(
            onPressed: () async {
              final filter = await showModalBottomSheet<ExpenseFilter>(
                context: context,
                isScrollControlled: true,
                showDragHandle: true,
                builder: (context) => const AskSheet(),
              );
              if (filter == null || !context.mounted) return;
              context.go(Uri(path: '/expenses', queryParameters: {
                if (filter.from != null) 'from': filter.from!,
                if (filter.to != null) 'to': filter.to!,
                if (filter.categoryId != null) 'categoryId': filter.categoryId!,
                if (filter.type != null) 'type': filter.type!.apiName,
                if (filter.query.isNotEmpty) 'q': filter.query,
              }).toString());
            },
            child: const Text('Ask'),
          ),
        ],
      ),
    );
  }
}

/// A chart's card before there is enough to draw: its title and what it needs.
Widget _notYet(BuildContext context, String title, String text) => AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          const SizedBox(height: 4),
          Text(text, style: TextStyle(color: Palette.of(context).muted)),
        ],
      ),
    );

/// The category heatmap and what changed, from spending per category in each of the last 12 cycles.
class _CategoryMonths extends ConsumerWidget {
  const _CategoryMonths();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _Loader<CategoryTrendsData>(
      load: () => ref.read(repositoryProvider).categoryTrends(count: _monthsShown),
      builder: (context, data) => _body(context, categoryTrends(data, todayIst())),
    );
  }

  Widget _body(BuildContext context, CategoryTrendSummary summary) {
    final p = Palette.of(context);
    final today = todayIst();
    final cycles = summary.cycles;
    final categories = summary.categories;
    int spentIn(int i) => i >= 0 ? categories.fold<int>(0, (t, c) => t + c.perCycle[i]) : 0;
    final first = [for (var i = 0; i < cycles.length; i++) i].where((i) => spentIn(i) > 0).firstOrNull;
    if (first == null || categories.isEmpty) return const SizedBox.shrink();
    final shown = [for (var i = first; i < cycles.length; i++) i];
    // One month has nothing to compare with: every cell would be its own darkest.
    if (shown.length < 2) {
      return _notYet(context, 'Categories month by month',
          'Shows once you have two months of spending, so you can see which categories go up and down.');
    }
    String month(int i) => cycleMonth(cycles[i].periodStart, cycles[i].periodEnd);
    final rows = categories.take(10).toList();
    final last = summary.lastIndex;
    final before = summary.beforeIndex;
    final canCompare = last >= 0 && before >= 0 && spentIn(last) > 0 && spentIn(before) > 0;
    final changes = canCompare ? categoryChanges(categories, last, before) : const <CategoryChange>[];
    Color shade(int level) => switch (level) {
          0 => p.surface2,
          1 => Color.alphaBlend(p.want.withValues(alpha: 0.18), p.surface),
          2 => Color.alphaBlend(p.want.withValues(alpha: 0.38), p.surface),
          3 => Color.alphaBlend(p.want.withValues(alpha: 0.62), p.surface),
          _ => p.want,
        };
    return _gap([
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Categories month by month', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text("Darker is more, compared with that category's own biggest month. Tap one to see its expenses.",
                style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    const SizedBox(width: 96),
                    for (final i in shown)
                      SizedBox(
                        width: 52,
                        child: Text(month(i).split(' ').first,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                                fontSize: 11,
                                color: i == summary.currentIndex ? p.text : p.muted,
                                fontWeight: i == summary.currentIndex ? FontWeight.w700 : FontWeight.w600)),
                      ),
                  ]),
                  const SizedBox(height: 4),
                  for (final c in rows)
                    () {
                      final max = shown.fold<int>(0, (m, i) => c.perCycle[i] > m ? c.perCycle[i] : m);
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Row(children: [
                          SizedBox(
                            width: 96,
                            child: Text(c.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 13)),
                          ),
                          for (final i in shown)
                            () {
                              final value = c.perCycle[i];
                              final level = heatLevel(value, max);
                              final end = cycles[i].periodEnd.compareTo(today) < 0 ? cycles[i].periodEnd : today;
                              return Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 1.5),
                                child: Semantics(
                                  label: '${c.name}, ${month(i)}: ${value > 0 ? formatPaiseShort(value) : 'nothing'}',
                                  button: value > 0,
                                  excludeSemantics: true,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: value <= 0
                                        ? null
                                        : () => context.go(categoryExpensesPath(
                                              categoryId: c.categoryId,
                                              type: c.type,
                                              splitByType: c.splitByType,
                                              from: cycles[i].periodStart,
                                              to: end,
                                            )),
                                    child: Container(
                                      width: 49,
                                      height: 36,
                                      alignment: Alignment.center,
                                      decoration:
                                          BoxDecoration(color: shade(level), borderRadius: BorderRadius.circular(6)),
                                      child: Text(
                                        value > 0 ? formatPaiseCompact(value) : '·',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: level == 4 ? FontWeight.w700 : FontWeight.w500,
                                          color: level == 4 ? Colors.white : (level == 0 ? p.muted : p.text),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }(),
                        ]),
                      );
                    }(),
                ],
              ),
            ),
          ],
        ),
      ),
      AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('What changed', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            Text(canCompare ? '${month(last)} against ${month(before)}' : 'Shows once two months have ended',
                style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 10),
            if (canCompare && changes.isEmpty) Text('Every category spent the same.', style: TextStyle(color: p.muted)),
            for (final c in changes)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(children: [
                      Expanded(child: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                      Text(
                        '${c.diffPaise > 0 ? '▲' : '▼'} ${formatPaiseShort(c.diffPaise.abs())}'
                        '${c.pct == null ? '' : ' (${c.pct! > 0 ? '+' : ''}${c.pct}%)'}',
                        style: TextStyle(fontWeight: FontWeight.w700, color: c.diffPaise > 0 ? p.danger : p.saveText),
                      ),
                    ]),
                    Text('${formatPaiseShort(c.beforePaise)} → ${formatPaiseShort(c.nowPaise)}',
                        style: TextStyle(color: p.muted, fontSize: 12)),
                  ],
                ),
              ),
          ],
        ),
      ),
    ]);
  }
}

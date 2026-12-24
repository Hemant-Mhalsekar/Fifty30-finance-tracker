import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/budget.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/meter.dart';
import '../../widgets/type_style.dart';

/// Budget details, like the website's Budgets page: each bucket against its plan, what it went on
/// by category, and the last six cycles. The arrows step through past cycles.
class BudgetsScreen extends ConsumerStatefulWidget {
  const BudgetsScreen({super.key});

  @override
  ConsumerState<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends ConsumerState<BudgetsScreen> {
  // null is the current cycle; otherwise a date inside the cycle on screen.
  String? _date;
  CycleReport? _report;
  List<CycleTotals>? _history;
  bool _loading = true;
  bool _noEarlier = false;
  String? _error;
  int _generation = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    final date = _date;
    final repo = ref.read(repositoryProvider);
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final report = await (date == null ? repo.currentReport() : repo.reportFor(date));
      if (!mounted || generation != _generation) return;
      setState(() => _report = report);
    } on ApiException catch (e) {
      if (!mounted || generation != _generation) return;
      setState(() {
        if (e.status == 404 && _report != null) {
          // Stepped back past the first cycle: stay on the one shown.
          _noEarlier = true;
          _date = _report!.cycle.periodStart;
        } else {
          _error = e.message;
        }
      });
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
    try {
      final history = await repo.history(date: _date);
      if (mounted && generation == _generation) setState(() => _history = history);
    } on ApiException {
      // The chart is extra; the page works without it.
    }
  }

  void _goTo(String date) {
    _date = date;
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return Scaffold(
      appBar: AppBar(title: const Text('Budgets')),
      body: SafeArea(
        top: false,
        child: report == null
            ? Center(
                child: _error == null
                    ? const CircularProgressIndicator()
                    : Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ErrorText(_error!),
                            const SizedBox(height: 12),
                            OutlinedButton(onPressed: _load, child: const Text('Try again')),
                          ],
                        ),
                      ),
              )
            : RefreshIndicator(onRefresh: _load, child: _body(context, report)),
      ),
    );
  }

  Widget _body(BuildContext context, CycleReport report) {
    final p = Palette.of(context);
    final cycle = report.cycle;
    final isCurrent = cycle.periodEnd.compareTo(todayIst()) >= 0;
    final history = _history;
    // The cycle before the one on screen, for a "last time" warning.
    final previous = history != null && history.length > 1 && history.last.cycle.periodStart == cycle.periodStart
        ? history[history.length - 2]
        : null;
    List<CategorySpend> byType(BudgetType type) => [for (final c in report.categories) if (c.type == type) c];
    final saved = report.savedPaise;

    String? overLastTime(int spent, int plan, String bucket) => previous != null && spent > plan
        ? 'Last cycle (${formatRange(previous.cycle.periodStart, previous.cycle.periodEnd)}) went over $bucket by ${formatPaiseShort(spent - plan)}.'
        : null;

    // Only for each category's limit line; the screen works without it.
    final limits = {
      for (final c in ref.watch(allCategoriesProvider).value ?? const <Category>[])
        if (c.limitPaise != null) c.id: c.limitPaise!,
    };
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Row(
          children: [
            IconButton(
              tooltip: 'Previous cycle',
              icon: const Icon(Icons.chevron_left),
              onPressed: _loading || _noEarlier ? null : () => _goTo(addDays(cycle.periodStart, -1)),
            ),
            Expanded(
              child: Column(
                children: [
                  Text(formatRange(cycle.periodStart, cycle.periodEnd),
                      style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16), textAlign: TextAlign.center),
                  Text(isCurrent ? 'Current cycle' : 'Past cycle', style: TextStyle(color: p.muted, fontSize: 13)),
                ],
              ),
            ),
            IconButton(
              tooltip: 'Next cycle',
              icon: const Icon(Icons.chevron_right),
              onPressed: _loading || isCurrent
                  ? null
                  : () {
                      _noEarlier = false;
                      _goTo(addDays(cycle.periodEnd, 1));
                    },
            ),
          ],
        ),
        if (_loading) const LinearProgressIndicator(minHeight: 2) else const SizedBox(height: 2),
        if (_noEarlier)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('There is no earlier cycle.', style: TextStyle(color: p.muted), textAlign: TextAlign.center),
          ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: ErrorText(_error!)),
        const SizedBox(height: 12),
        _BucketCard(
          limits: limits,
          title: 'Needs · ${cycle.needsPct}%',
          type: BudgetType.need,
          figures: [
            ('Allocated', report.needs.allocatedPaise),
            ('Spent', report.needs.spentPaise),
            (report.needs.overspent ? 'Over by' : 'Left', report.needs.remainingPaise.abs()),
          ],
          value: report.needs.spentPaise,
          max: report.needs.allocatedPaise,
          over: report.needs.overspent,
          usedLabel: 'used',
          rows: byType(BudgetType.need),
          warning: previous == null ? null : overLastTime(previous.needsSpentPaise, previous.cycle.needsPaise, 'Needs'),
        ),
        const SizedBox(height: 12),
        _BucketCard(
          limits: limits,
          title: 'Wants · ${cycle.wantsPct}%',
          type: BudgetType.want,
          figures: [
            ('Allocated', report.wants.allocatedPaise),
            ('Spent', report.wants.spentPaise),
            (report.wants.overspent ? 'Over by' : 'Left', report.wants.remainingPaise.abs()),
          ],
          value: report.wants.spentPaise,
          max: report.wants.allocatedPaise,
          over: report.wants.overspent,
          usedLabel: 'used',
          rows: byType(BudgetType.want),
          warning: previous == null ? null : overLastTime(previous.wantsSpentPaise, previous.cycle.wantsPaise, 'Wants'),
        ),
        const SizedBox(height: 12),
        _BucketCard(
          limits: limits,
          title: 'Savings · ${cycle.savingsPct}%',
          type: BudgetType.investment,
          figures: [
            ('Target', report.plannedSavingsPaise),
            (saved < 0 ? 'Deficit' : (isCurrent ? 'Saved so far' : 'Saved'), saved.abs()),
            report.investedPaise > 0
                ? ('Invested', report.investedPaise)
                : ('To save', saved >= report.plannedSavingsPaise ? 0 : report.plannedSavingsPaise - saved),
          ],
          value: saved < 0 ? 0 : saved,
          max: report.plannedSavingsPaise,
          over: saved < 0,
          usedLabel: 'saved',
          rows: byType(BudgetType.investment),
          rowsTitle: 'Investments',
          emptyText: 'No investments logged in this cycle.',
        ),
        if (history != null && history.isNotEmpty) ...[
          const SizedBox(height: 12),
          _HistoryCard(items: history, currentStart: cycle.periodStart),
        ],
      ],
    );
  }
}

class _BucketCard extends StatelessWidget {
  const _BucketCard({
    required this.limits,
    required this.title,
    required this.type,
    required this.figures,
    required this.value,
    required this.max,
    required this.over,
    required this.usedLabel,
    required this.rows,
    this.rowsTitle,
    this.emptyText = 'Nothing spent here in this cycle.',
    this.warning,
  });

  final Map<String, int> limits;
  final String title;
  final BudgetType type;
  final List<(String, int)> figures;
  final int value;
  final int max;
  final bool over;
  final String usedLabel;
  final List<CategorySpend> rows;
  final String? rowsTitle;
  final String emptyText;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final style = typeStyle(context, type);
    final percent = percentOf(value, max);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: style.color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              Pill(
                over ? (type == BudgetType.investment ? 'Deficit' : 'Over plan') : '$percent% $usedLabel',
                background: over ? p.dangerSoft : style.soft,
                foreground: over ? p.danger : style.text,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final (label, paise) in figures)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
                      const SizedBox(height: 2),
                      Text(formatPaiseShort(paise),
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: over && (label == 'Over by' || label == 'Deficit') ? p.danger : null,
                          )),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Meter(
            parts: [(share: max > 0 ? value / max : (value > 0 ? 1.0 : 0.0), color: over ? p.danger : style.color)],
            semanticLabel: '$title: $percent% $usedLabel',
          ),
          const Divider(height: 28),
          Text(rowsTitle ?? 'Where it went', style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            Text(emptyText, style: TextStyle(color: p.muted))
          else
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(children: [
                              TextSpan(text: row.archived ? '${row.name} (archived)' : row.name),
                              TextSpan(
                                text: ' · ${row.expenseCount} ${row.expenseCount == 1 ? 'expense' : 'expenses'}',
                                style: TextStyle(color: p.muted, fontSize: 12),
                              ),
                            ]),
                          ),
                        ),
                        Text(formatPaiseShort(row.spentPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                      ],
                    ),
                    if (limits[row.categoryId] case final limit?) _LimitLine(spent: row.spentPaise, limit: limit),
                    const SizedBox(height: 6),
                    // A share of the bucket's plan, so the bars add up to the plan.
                    Meter(
                      height: 6,
                      parts: [(share: max > 0 ? row.spentPaise / max : 0.0, color: style.color)],
                      semanticLabel: '${row.name}: ${percentOf(row.spentPaise, max)}% of the plan',
                    ),
                  ],
                ),
              ),
          if (warning != null) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.warnBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: p.warnBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 18, color: p.wantText),
                  const SizedBox(width: 8),
                  Expanded(child: Text(warning!, style: const TextStyle(fontSize: 13))),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// The last few cycles as bars of income: needs, wants, then what was saved.
class _HistoryCard extends StatelessWidget {
  const _HistoryCard({required this.items, required this.currentStart});

  final List<CycleTotals> items;
  final String currentStart;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    Widget key(String name, Color color) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(width: 8, height: 8, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
            const SizedBox(width: 4),
            Text(name, style: TextStyle(color: p.muted, fontSize: 12)),
          ],
        );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Past cycles', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          Text(items.length == 1 ? 'This cycle' : 'Last ${items.length} cycles, as a share of income',
              style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 8),
          Wrap(spacing: 12, children: [key('Needs', p.need), key('Wants', p.want), key('Saved', p.save)]),
          const SizedBox(height: 8),
          for (final item in items.reversed) _historyRow(context, item),
        ],
      ),
    );
  }

  Widget _historyRow(BuildContext context, CycleTotals item) {
    final p = Palette.of(context);
    final income = item.cycle.salaryPaise + item.cycle.bonusPaise;
    double share(int paise) => income > 0 ? paise / income : 0.0;
    final saved = item.savedPaise;
    final strong = item.cycle.periodStart == currentStart;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(formatRange(item.cycle.periodStart, item.cycle.periodEnd),
                    style: TextStyle(fontWeight: strong ? FontWeight.w700 : FontWeight.w500)),
              ),
              const SizedBox(width: 8),
              // Flexible: with large text it wraps instead of pushing past the edge.
              Flexible(
                child: Text(
                  saved < 0 ? 'Deficit ${formatPaiseShort(-saved)}' : 'Saved ${formatPaiseShort(saved)}',
                  textAlign: TextAlign.end,
                  style: TextStyle(color: saved < 0 ? p.danger : p.saveText, fontWeight: FontWeight.w600, fontSize: 13),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Meter(
            height: 10,
            parts: [
              (share: share(item.needsSpentPaise), color: p.need),
              (share: share(item.wantsSpentPaise), color: p.want),
              (share: share(saved < 0 ? 0 : saved), color: p.save),
            ],
            semanticLabel: '${formatRange(item.cycle.periodStart, item.cycle.periodEnd)}: '
                'needs ${formatPaiseShort(item.needsSpentPaise)}, wants ${formatPaiseShort(item.wantsSpentPaise)}, '
                '${saved < 0 ? 'deficit ${formatPaiseShort(-saved)}' : 'saved ${formatPaiseShort(saved)}'} '
                'of income ${formatPaiseShort(income)}',
          ),
          const SizedBox(height: 4),
          Text(
            'Income ${formatPaiseShort(income)} · Needs ${formatPaiseShort(item.needsSpentPaise)} · Wants ${formatPaiseShort(item.wantsSpentPaise)}'
            '${item.investedPaise > 0 ? ' · Invested ${formatPaiseShort(item.investedPaise)}' : ''}',
            style: TextStyle(color: p.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

/// "₹600 left of its ₹3,000 limit", amber from 80%, red once used up. The website's LimitLine.
class _LimitLine extends StatelessWidget {
  const _LimitLine({required this.spent, required this.limit});

  final int spent;
  final int limit;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final level = alertLevel(spent, limit);
    final text = spent > limit
        ? '${formatPaiseShort(spent - limit)} over its ${formatPaiseShort(limit)} limit'
        : '${formatPaiseShort(limit - spent)} left of its ${formatPaiseShort(limit)} limit';
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Text(text,
          style: TextStyle(
            fontSize: 13,
            color: switch (level) { AlertLevel.reached => p.danger, AlertLevel.near => p.wantText, null => p.muted },
            fontWeight: level == null ? FontWeight.w400 : FontWeight.w600,
          )),
    );
  }
}

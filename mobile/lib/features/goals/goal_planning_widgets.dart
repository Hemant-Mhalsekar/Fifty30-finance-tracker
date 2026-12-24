import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/goal_planning.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/device_prefs.dart';
import '../../widgets/app_card.dart';
import '../../widgets/card_header.dart';

// The Goals screen's planning parts, like the website's: filters, the timeline, the planner with
// pay day's split, the leftover sweep, "what if", the progress chart and the Take out / Bought it /
// Drop sheet.

const _filterLabels = {
  GoalFilter.all: 'All',
  GoalFilter.active: 'Active',
  GoalFilter.almost: 'Almost there',
  GoalFilter.completed: 'Completed',
  GoalFilter.dropped: 'Dropped',
};

const _priorityLabels = {
  PriorityFilter.any: 'Any priority',
  PriorityFilter.high: 'High priority',
  PriorityFilter.medium: 'Medium priority',
  PriorityFilter.low: 'Low priority',
};

const _sortLabels = {GoalSort.plan: 'Plan order', GoalSort.left: 'Smallest amount left', GoalSort.date: 'Soonest date'};

/// Filter chips (only those with goals, plus the chosen one) and the sort.
class GoalFiltersBar extends StatelessWidget {
  const GoalFiltersBar({
    super.key,
    required this.goals,
    required this.filter,
    required this.sort,
    required this.priority,
    required this.onFilter,
    required this.onSort,
    required this.onPriority,
  });

  final List<Goal> goals;
  final GoalFilter filter;
  final GoalSort sort;
  final PriorityFilter priority;
  final ValueChanged<GoalFilter> onFilter;
  final ValueChanged<GoalSort> onSort;
  final ValueChanged<PriorityFilter> onPriority;

  @override
  Widget build(BuildContext context) {
    final counts = goalCounts(goals, priority);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            for (final f in GoalFilter.values)
              if (f == GoalFilter.all || counts[f]! > 0 || f == filter)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('${_filterLabels[f]} ${counts[f]}'),
                    selected: filter == f,
                    showCheckmark: false,
                    onSelected: (_) => onFilter(f),
                  ),
                ),
          ]),
        ),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          children: [
            PopupMenuButton<PriorityFilter>(
              tooltip: 'Priority',
              initialValue: priority,
              onSelected: onPriority,
              itemBuilder: (context) => [
                for (final v in PriorityFilter.values) PopupMenuItem(value: v, child: Text(_priorityLabels[v]!)),
              ],
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  const Icon(Icons.flag_outlined, size: 18),
                  const SizedBox(width: 6),
                  Text(_priorityLabels[priority]!),
                ]),
              ),
            ),
            PopupMenuButton<GoalSort>(
            tooltip: 'Sort goals',
            initialValue: sort,
            onSelected: onSort,
            itemBuilder: (context) => [for (final s in GoalSort.values) PopupMenuItem(value: s, child: Text(_sortLabels[s]!))],
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.sort, size: 18),
                const SizedBox(width: 6),
                Text(_sortLabels[sort]!),
              ]),
            ),
          ),
          ],
        ),
      ],
    );
  }
}

/// Every open goal on one line from now: the bar ends when it's reached at its current plan, the
/// mark is the date chosen.
class GoalTimelineCard extends StatelessWidget {
  const GoalTimelineCard({super.key, required this.goals, required this.cycleEnd});

  final List<Goal> goals;
  final String cycleEnd;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final today = todayIst();
    final rows = [
      for (final g in [for (final g in goals) if (g.open) g]..sort(planOrder))
        (
          goal: g,
          finish: switch (cyclesToFinish(g.remainingPaise, g.plannedPaise ?? g.perCyclePaise)) {
            final c? => finishDate(cycleEnd, c),
            null => null,
          },
        ),
    ];
    if (rows.isEmpty) return const SizedBox.shrink();
    var furthest = 12;
    for (final r in rows) {
      for (final d in [r.goal.targetDate, r.finish ?? r.goal.targetDate]) {
        final m = monthsBetween(today, d) + 1;
        if (m > furthest) furthest = m;
      }
    }
    final span = furthest > 120 ? 120 : furthest;
    double at(String iso) => ((monthsBetween(today, iso) + 0.5) / span).clamp(0.0, 1.0);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(title: 'Timeline', subtitle: 'When each goal is reached at its current plan. The line is the date you chose.'),
          for (final r in rows)
            Semantics(
              label: '${r.goal.name}: ${r.finish == null ? 'not reached at this plan' : 'reached ${monthLabel(r.finish!)}'}, '
                  'date chosen ${monthLabel(r.goal.targetDate)}',
              child: ExcludeSemantics(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Builder(builder: (context) {
                    final isLate = r.finish != null && r.finish!.compareTo(cycleEndFor(cycleEnd, r.goal.targetDate)) > 0;
                    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Row(children: [
                        Expanded(child: Text(r.goal.name, style: const TextStyle(fontWeight: FontWeight.w600))),
                        Text(r.finish == null ? 'Not reached' : monthLabel(r.finish!),
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: isLate ? p.wantText : p.saveText)),
                      ]),
                      const SizedBox(height: 6),
                      LayoutBuilder(builder: (context, box) {
                        final w = box.maxWidth;
                        return SizedBox(
                          height: 18,
                          child: Stack(clipBehavior: Clip.none, children: [
                            Positioned(
                              left: 0,
                              right: 0,
                              top: 4,
                              height: 10,
                              child: DecoratedBox(
                                  decoration: BoxDecoration(color: p.track, borderRadius: BorderRadius.circular(5))),
                            ),
                            Positioned(
                              left: 0,
                              top: 4,
                              height: 10,
                              width: w * (r.finish == null ? 1 : at(r.finish!)),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: r.finish == null ? p.border : (isLate ? p.want : p.save),
                                  borderRadius: BorderRadius.circular(5),
                                ),
                              ),
                            ),
                            Positioned(
                              left: (w * at(r.goal.targetDate) - 1).clamp(0.0, w - 2),
                              top: 0,
                              width: 2,
                              height: 18,
                              child: ColoredBox(color: p.text),
                            ),
                          ]),
                        );
                      }),
                    ]);
                  }),
                ),
              ),
            ),
          Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(monthLabel(today), style: TextStyle(color: p.muted, fontSize: 12)),
            Text(monthLabel(addMonths(today, span - 1)), style: TextStyle(color: p.muted, fontSize: 12)),
          ]),
        ],
      ),
    );
  }
}

/// The planner: a slider per goal moves its finish date; the fixes fit it in the plan or take
/// some from Wants; "Save plan" gives each changed goal the date its amount reaches. Then pay day's
/// split.
class GoalPlannerCard extends ConsumerStatefulWidget {
  const GoalPlannerCard({super.key, required this.data, required this.cycleEnd});

  final GoalsOverview data;
  final String cycleEnd;

  @override
  ConsumerState<GoalPlannerCard> createState() => _GoalPlannerCardState();
}

// ₹100 steps on the sliders, like the plans the server works out.
const _step = 10000;

class _GoalPlannerCardState extends ConsumerState<GoalPlannerCard> {
  late Map<String, int> _amounts = startingAmounts(widget.data.goals);
  int _fromWants = 0;
  bool _busy = false;
  String? _error;
  late final _payday = TextEditingController(text: '${_defaultPayday() ~/ 100}');

  int _defaultPayday() {
    final need = widget.data.goals.where((g) => g.open).fold(
        0, (t, g) => t + (g.perCyclePaise < g.remainingPaise ? g.perCyclePaise : g.remainingPaise));
    final plan = widget.data.plannedSavingsPaise < 0 ? 0 : widget.data.plannedSavingsPaise;
    return plan < need ? plan : need;
  }

  @override
  void didUpdateWidget(GoalPlannerCard old) {
    super.didUpdateWidget(old);
    if (old.data != widget.data) _amounts = startingAmounts(widget.data.goals);
  }

  @override
  void dispose() {
    _payday.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final message = await action();
      ref.invalidate(goalsProvider);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final open = [for (final g in widget.data.goals) if (g.open) g]..sort(planOrder);
    if (open.isEmpty) return const SizedBox.shrink();
    final plan = widget.data.plannedSavingsPaise < 0 ? 0 : widget.data.plannedSavingsPaise;
    final budget = plan + _fromWants;
    final total = open.fold(0, (t, g) => t + (_amounts[g.id] ?? 0));
    final over = total - budget;
    final maxFromWants = widget.data.wantsPlanPaise ~/ 2 ~/ _step * _step;
    final changed = [for (final g in open) if ((_amounts[g.id] ?? 0) != (g.plannedPaise ?? g.perCyclePaise)) g];
    final big = total > budget ? total : budget;
    final paydayPaise = parseRupeesToPaise(_payday.text);
    final preview = paydayPaise == null ? <String, int>{} : allocate(widget.data.goals, paydayPaise);

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CardHeader(
              title: 'Plan this cycle',
              subtitle: "Share your savings plan across goals. Drag a goal's amount and its finish date moves."),
          Text.rich(TextSpan(children: [
            TextSpan(text: formatPaiseShort(total), style: const TextStyle(fontWeight: FontWeight.w700)),
            const TextSpan(text: ' planned of '),
            TextSpan(text: formatPaiseShort(budget), style: const TextStyle(fontWeight: FontWeight.w700)),
            if (_fromWants > 0) TextSpan(text: ' (incl. ${formatPaiseShort(_fromWants)} from Wants)', style: TextStyle(color: p.muted)),
          ])),
          const SizedBox(height: 4),
          Text(
            over > 0 ? '${formatPaiseShort(over)} more than you have' : '${formatPaiseShort(-over)} to spare',
            style: TextStyle(fontWeight: FontWeight.w600, color: over > 0 ? p.danger : p.saveText),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: SizedBox(
              height: 10,
              child: Row(children: [
                Expanded(flex: ((total < budget ? total : budget) * 1000 ~/ (big == 0 ? 1 : big)) + 1, child: ColoredBox(color: p.save)),
                if (over > 0) Expanded(flex: over * 1000 ~/ big + 1, child: ColoredBox(color: p.danger)),
                if (over <= 0) Expanded(flex: (-over) * 1000 ~/ (big == 0 ? 1 : big) + 1, child: ColoredBox(color: p.track)),
              ]),
            ),
          ),
          if (over > 0) ...[
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 8, children: [
              OutlinedButton(
                onPressed: () => setState(() => _amounts = allocate(open, budget)),
                child: const Text('Fit my savings plan'),
              ),
              if (maxFromWants > _fromWants)
                OutlinedButton(
                  onPressed: () => setState(() {
                    final want = ((_fromWants + over + _step - 1) ~/ _step) * _step;
                    _fromWants = want > maxFromWants ? maxFromWants : want;
                  }),
                  child: Text('Take ${formatPaiseShort((((over + _step - 1) ~/ _step) * _step).clamp(0, maxFromWants - _fromWants))} from Wants'),
                ),
            ]),
          ],
          const SizedBox(height: 8),
          for (final g in open) _PlannerRow(goal: g, amount: _amounts[g.id] ?? 0, cycleEnd: widget.cycleEnd,
              onChanged: (v) => setState(() => _amounts = {..._amounts, g.id: v})),
          if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
          const SizedBox(height: 8),
          Row(children: [
            FilledButton(
              onPressed: _busy || changed.isEmpty
                  ? null
                  : () => _run(() async {
                        final repo = ref.read(repositoryProvider);
                        for (final g in changed) {
                          final per = _amounts[g.id] ?? 0;
                          final cycles = cyclesToFinish(g.remainingPaise, per);
                          if (cycles == null || per <= 0) continue;
                          await repo.updateGoal(
                            g.id,
                            GoalInput(
                              name: g.name,
                              targetPaise: g.targetPaise,
                              savedPaise: g.savedPaise,
                              targetDate: finishDate(widget.cycleEnd, cycles),
                              priority: g.priority,
                              horizon: g.horizonChosen ? g.horizon : null,
                              plannedPaise: per,
                            ),
                          );
                        }
                        return 'Plan saved. Each goal now has the date its amount reaches.';
                      }),
              child: const Text('Save plan'),
            ),
            const SizedBox(width: 8),
            TextButton(
              onPressed: _busy || changed.isEmpty
                  ? null
                  : () => setState(() {
                        _amounts = startingAmounts(widget.data.goals);
                        _fromWants = 0;
                      }),
              child: const Text('Reset'),
            ),
          ]),
          const Divider(height: 32),
          const CardHeader(
              title: 'Pay day: put aside across goals',
              subtitle: "Shared in plan order, each up to what it needs this cycle. Each goal's history gets a line."),
          Row(children: [
            Expanded(
              child: TextField(
                controller: _payday,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: fieldDecoration(context, 'Amount', prefixText: '₹ '),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(width: 10),
            FilledButton(
              onPressed: _busy || paydayPaise == null || paydayPaise <= 0
                  ? null
                  : () => _run(() async {
                        final added = await ref.read(repositoryProvider).putAsideAcrossGoals(paydayPaise);
                        final sum = added.fold(0, (t, a) => t + a.amountPaise);
                        return '${formatPaiseShort(sum)} put aside across ${added.length} '
                            '${added.length == 1 ? 'goal' : 'goals'}.';
                      }),
              child: const Text('Put aside'),
            ),
          ]),
          const SizedBox(height: 8),
          for (final g in open)
            if ((preview[g.id] ?? 0) > 0)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Row(children: [
                  Expanded(child: Text(g.name)),
                  Text(formatPaiseShort(preview[g.id]!), style: const TextStyle(fontWeight: FontWeight.w600)),
                ]),
              ),
        ],
      ),
    );
  }
}

class _PlannerRow extends StatelessWidget {
  const _PlannerRow({required this.goal, required this.amount, required this.cycleEnd, required this.onChanged});

  final Goal goal;
  final int amount;
  final String cycleEnd;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final twice = goal.perCyclePaise * 2 > _step ? goal.perCyclePaise * 2 : _step;
    final capped = goal.remainingPaise < twice ? goal.remainingPaise : twice;
    final raw = ((capped + _step - 1) ~/ _step) * _step;
    final max = raw < 100000 ? 100000 : raw;
    final cycles = cyclesToFinish(goal.remainingPaise, amount);
    final finish = cycles == null ? null : finishDate(cycleEnd, cycles);
    final by = finish == null ? 0 : cyclesLate(cycleEnd, goal.targetDate, finish);
    final when = finish == null
        ? 'Nothing a cycle: not reached'
        : 'Reached ${monthLabel(finish)}${by == 0 ? ', on time' : by > 0 ? ', $by ${by == 1 ? 'cycle' : 'cycles'} after your date' : ', ${-by} ${by == -1 ? 'cycle' : 'cycles'} early'}';
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(goal.name, style: const TextStyle(fontWeight: FontWeight.w600))),
          Text('${formatPaiseShort(amount)} a cycle', style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        Slider(
          value: (amount > max ? max : amount).toDouble(),
          max: max.toDouble(),
          divisions: max ~/ _step,
          label: formatPaiseShort(amount),
          semanticFormatterCallback: (v) => '${formatPaiseShort(v.round())} a cycle for ${goal.name}',
          onChanged: (v) => onChanged((v / _step).round() * _step),
        ),
        Text('$when · ${formatPaiseShort(goal.remainingPaise)} to go',
            style: TextStyle(fontSize: 13, color: finish != null && by > 0 ? p.wantText : p.saveText)),
      ]),
    );
  }
}

/// "₹2,000 was left in Wants last cycle. Put it in Laptop?" Early in a new cycle, once per cycle.
class LeftoverSweepCard extends ConsumerStatefulWidget {
  const LeftoverSweepCard({super.key, required this.goals});

  final List<Goal> goals;

  @override
  ConsumerState<LeftoverSweepCard> createState() => _LeftoverSweepCardState();
}

class _LeftoverSweepCardState extends ConsumerState<LeftoverSweepCard> {
  ({String periodStart, int wantsLeftPaise})? _left;
  String? _goalId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    ref.read(repositoryProvider).history().then((h) {
      if (mounted) setState(() => _left = leftover(h, todayIst()));
    }, onError: (_) {});
  }

  @override
  Widget build(BuildContext context) {
    final swept = ref.watch(devicePrefsProvider.select((d) => d.sweptCycles));
    final left = _left;
    final open = [for (final g in widget.goals) if (g.open) g]..sort(planOrder);
    if (left == null || open.isEmpty || swept.contains(left.periodStart)) return const SizedBox.shrink();
    final p = Palette.of(context);
    final chosen = open.firstWhere((g) => g.id == _goalId, orElse: () => open.first);
    final amount = left.wantsLeftPaise < chosen.remainingPaise ? left.wantsLeftPaise : chosen.remainingPaise;
    void dismiss() => ref.read(devicePrefsProvider.notifier).update((d) => d.copyWith(sweptCycles: [
          ...(d.sweptCycles.length > 11 ? d.sweptCycles.sublist(d.sweptCycles.length - 11) : d.sweptCycles),
          left.periodStart,
        ]));
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        color: p.saveSoft,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          CardHeader(
              title: '${formatPaiseShort(left.wantsLeftPaise)} was left in Wants last cycle',
              subtitle: 'Move it into a goal before it gets spent.'),
          DropdownButtonFormField<String>(
            initialValue: chosen.id,
            decoration: fieldDecoration(context, 'Goal'),
            items: [for (final g in open) DropdownMenuItem(value: g.id, child: Text(g.name))],
            onChanged: (id) => setState(() => _goalId = id),
          ),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              onPressed: _busy || amount <= 0
                  ? null
                  : () async {
                      setState(() => _busy = true);
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        await ref.read(repositoryProvider).addToGoal(chosen.id, amount);
                        dismiss();
                        ref.invalidate(goalsProvider);
                        messenger.showSnackBar(
                            SnackBar(content: Text('${formatPaiseShort(amount)} moved into ${chosen.name}.')));
                      } on ApiException catch (e) {
                        messenger.showSnackBar(SnackBar(content: Text(e.message)));
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              child: Text('Put ${formatPaiseShort(amount)} in ${chosen.name}'),
            ),
            TextButton(onPressed: dismiss, child: const Text('Not now')),
          ]),
        ]),
      ),
    );
  }
}

/// "What if, each cycle: +₹500 +₹1,000 +₹2,000" and how much sooner each gets there.
class GoalWhatIf extends StatefulWidget {
  const GoalWhatIf({super.key, required this.goal, required this.cycleEnd});

  final Goal goal;
  final String cycleEnd;

  @override
  State<GoalWhatIf> createState() => _GoalWhatIfState();
}

class _GoalWhatIfState extends State<GoalWhatIf> {
  int? _extra;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final r = _extra == null ? null : whatIf(widget.goal, _extra!, widget.cycleEnd);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        Text('What if, each cycle:', style: TextStyle(color: p.muted, fontSize: 13)),
        for (final x in const [50000, 100000, 200000])
          ChoiceChip(
            label: Text('+${formatPaiseShort(x)}'),
            selected: _extra == x,
            showCheckmark: false,
            onSelected: (_) => setState(() => _extra = _extra == x ? null : x),
          ),
      ]),
      if (r != null)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Semantics(
            liveRegion: true,
            child: Text(
              '${formatPaiseShort(r.perCyclePaise)} a cycle reaches it in ${monthLabel(r.finish)}'
              '${r.monthsSooner > 0 ? ', ${r.monthsSooner} ${r.monthsSooner == 1 ? 'month' : 'months'} sooner.' : '. About the same time.'}',
              style: TextStyle(color: p.saveText),
            ),
          ),
        ),
    ]);
  }
}

/// Saved over time (the history added up) against a straight line from the first entry to the target.
class GoalProgressChart extends StatelessWidget {
  const GoalProgressChart({super.key, required this.history, required this.targetPaise, required this.targetDate});

  final List<GoalContribution> history;
  final int targetPaise;
  final String targetDate;

  @override
  Widget build(BuildContext context) {
    final points = progressPoints(history);
    if (points.isEmpty) return const SizedBox.shrink();
    final p = Palette.of(context);
    return Semantics(
      label: 'Saved ${formatPaiseShort(points.last.savedPaise)} of ${formatPaiseShort(targetPaise)} so far, against the plan',
      child: ExcludeSemantics(
        child: SizedBox(
          height: 120,
          width: double.infinity,
          child: CustomPaint(painter: _ProgressPainter(points, targetPaise, targetDate, p)),
        ),
      ),
    );
  }
}

class _ProgressPainter extends CustomPainter {
  _ProgressPainter(this.points, this.target, this.targetDate, this.p);

  final List<({String date, int savedPaise})> points;
  final int target;
  final String targetDate;
  final Palette p;

  @override
  void paint(Canvas canvas, Size size) {
    double day(String iso) => DateTime.parse(iso).millisecondsSinceEpoch / 86400000;
    final start = day(points.first.date);
    var end = day(targetDate);
    if (day(points.last.date) > end) end = day(points.last.date);
    if (end <= start) end = start + 1;
    var max = target;
    for (final pt in points) {
      if (pt.savedPaise > max) max = pt.savedPaise;
    }
    double x(String iso) => 4 + (day(iso) - start) / (end - start) * (size.width - 8);
    double y(int paise) => size.height - 6 - paise / (max == 0 ? 1 : max) * (size.height - 12);
    final dashed = Paint()
      ..color = p.muted
      ..strokeWidth = 1.5;
    // The plan: a straight line from the first entry to the target on its date, drawn dashed.
    final from = Offset(x(points.first.date), y(points.first.savedPaise));
    final to = Offset(x(targetDate), y(target));
    const dashes = 24;
    for (var i = 0; i < dashes; i += 2) {
      canvas.drawLine(Offset.lerp(from, to, i / dashes)!, Offset.lerp(from, to, (i + 1) / dashes)!, dashed);
    }
    canvas.drawLine(Offset(4, y(target)), Offset(size.width - 4, y(target)), Paint()..color = p.border);
    final path = Path()..moveTo(x(points.first.date), y(0));
    path.lineTo(x(points.first.date), y(points.first.savedPaise));
    for (var i = 1; i < points.length; i++) {
      path.lineTo(x(points[i].date), y(points[i - 1].savedPaise));
      path.lineTo(x(points[i].date), y(points[i].savedPaise));
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = p.save
          ..strokeWidth = 2.5
          ..style = PaintingStyle.stroke);
    canvas.drawCircle(Offset(x(points.last.date), y(points.last.savedPaise)), 3.5, Paint()..color = p.save);
  }

  @override
  bool shouldRepaint(_ProgressPainter old) => old.points != points || old.target != target;
}

/// Take out, Bought it and Drop, in a sheet. Returns the message to show, or null.
Future<String?> showGoalActions(BuildContext context, WidgetRef ref, Goal goal) =>
    showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _GoalActionsSheet(goal: goal),
    );

class _GoalActionsSheet extends ConsumerStatefulWidget {
  const _GoalActionsSheet({required this.goal});

  final Goal goal;

  @override
  ConsumerState<_GoalActionsSheet> createState() => _GoalActionsSheetState();
}

class _GoalActionsSheetState extends ConsumerState<_GoalActionsSheet> {
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String message) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      ref.invalidate(goalsProvider);
      if (mounted) Navigator.of(context).pop(message);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final g = widget.goal;
    final repo = ref.read(repositoryProvider);
    final out = parseRupeesToPaise(_amount.text);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(g.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          if (g.savedPaise > 0) ...[
            const Text('Take money out', style: TextStyle(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: TextField(
                  controller: _amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: fieldDecoration(context, 'Amount', prefixText: '₹ ', hint: '${g.savedPaise ~/ 100}'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton(
                onPressed: _busy || out == null || out <= 0
                    ? null
                    : () => _run(() => repo.withdrawFromGoal(g.id, out),
                        '${formatPaiseShort(out)} taken out of ${g.name}.'),
                child: const Text('Take out'),
              ),
            ]),
            const SizedBox(height: 20),
          ],
          FilledButton.tonal(
            onPressed: _busy ? null : () => _run(() => repo.setGoalState(g.id, 'bought'), '${g.name} marked bought. Well done!'),
            child: const Text('Bought it'),
          ),
          const SizedBox(height: 4),
          Text("Moves the goal to Completed with today's date.", style: TextStyle(color: p.muted, fontSize: 13)),
          const SizedBox(height: 12),
          OutlinedButton(
            onPressed: _busy
                ? null
                : () => _run(() => repo.setGoalState(g.id, 'drop'),
                    "${g.name} dropped. It's under Dropped, with its money and history, to restore later."),
            child: const Text('Drop for now'),
          ),
          const SizedBox(height: 4),
          Text('Takes it out of the plan; Restore puts it back.', style: TextStyle(color: p.muted, fontSize: 13)),
          if (_error != null) ...[const SizedBox(height: 10), ErrorText(_error!)],
        ]),
      ),
    );
  }
}

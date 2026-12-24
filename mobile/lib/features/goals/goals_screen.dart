import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/goal_planning.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/appear.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/goal_celebration.dart';
import '../../widgets/meter.dart';
import 'goal_planning_widgets.dart';

/// Saving goals: "Goa trip, ₹40,000 by May". Fifty30 works out what to put aside each pay cycle and
/// compares it with the savings plan and what was actually saved; "Get tips" asks the coach.
class GoalsScreen extends ConsumerStatefulWidget {
  const GoalsScreen({super.key});

  @override
  ConsumerState<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends ConsumerState<GoalsScreen> {
  GoalFilter _filter = GoalFilter.all;
  PriorityFilter _priority = PriorityFilter.any;
  GoalSort _sort = GoalSort.plan;

  Future<void> _open(BuildContext context, WidgetRef ref, [Goal? goal]) async {
    // true when saved; the goal itself when this save reached it.
    final changed = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _GoalSheet(goal: goal),
    );
    if (changed == null) return;
    ref.invalidate(goalsProvider);
    if (changed is Goal && context.mounted) await showGoalReached(context, changed);
  }

  @override
  Widget build(BuildContext context) {
    final goals = ref.watch(goalsProvider);
    // Plans finish at the end of a pay cycle; the planner and timeline wait for it.
    final cycleEnd = ref.watch(reportProvider).value?.cycle.periodEnd;
    return Scaffold(
      appBar: AppBar(title: const Text('Saving goals')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New goal'),
      ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(goalsProvider);
            await ref.read(goalsProvider.future);
          },
          child: goals.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(padding: const EdgeInsets.all(20), children: [ErrorText(e.toString())]),
            data: (data) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
              children: [
                if (data.goals.isEmpty)
                  EmptyState(
                    icon: Icons.savings_outlined,
                    title: 'No saving goals yet',
                    body: 'Saving up for a trip, a phone or an emergency fund? Add a goal with the amount and the '
                        'date, and Fifty30 works out how much to put aside each pay cycle.',
                    action: 'Add a goal',
                    onAction: () => _open(context, ref),
                  )
                else ...[
                  LeftoverSweepCard(goals: data.goals),
                  _Overview(data: data),
                  const SizedBox(height: 12),
                  if (data.goals.any((g) => g.open)) ...[
                    _Coach(key: ValueKey(data.perCyclePaise)),
                    const SizedBox(height: 12),
                  ],
                  if (cycleEnd != null && data.goals.any((g) => g.open)) ...[
                    GoalTimelineCard(goals: data.goals, cycleEnd: cycleEnd),
                    const SizedBox(height: 12),
                    GoalPlannerCard(data: data, cycleEnd: cycleEnd),
                    const SizedBox(height: 12),
                  ],
                  GoalFiltersBar(
                    goals: data.goals,
                    filter: _filter,
                    sort: _sort,
                    priority: _priority,
                    onPriority: (v) => setState(() => _priority = v),
                    onFilter: (f) => setState(() => _filter = f),
                    onSort: (v) => setState(() => _sort = v),
                  ),
                  if (shownGoals(data.goals, _filter, _sort, _priority).isEmpty)
                    const Padding(padding: EdgeInsets.symmetric(vertical: 16), child: Text('No goals here. Try another filter.')),
                ],
                for (final goal in shownGoals(data.goals, _filter, _sort, _priority)) ...[
                  _GoalCard(
                    goal: goal,
                    cycleEnd: cycleEnd,
                    // Within reach on its own: other goals are what squeeze it.
                    crowded: goal.perCyclePaise <= data.plannedSavingsPaise + data.wantsPlanPaise ~/ 2,
                    onEdit: () => _open(context, ref, goal),
                  ),
                  const SizedBox(height: 12),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Overview extends StatelessWidget {
  const _Overview({required this.data});

  final GoalsOverview data;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final base = data.averageSavedPaise ?? data.plannedSavingsPaise;
    final gap = data.perCyclePaise - base;
    final against = data.averageSavedPaise != null ? "what you've saved lately" : 'your savings plan';
    // Dropped goals are out of the plan, so out of the totals too.
    final kept = [for (final g in data.goals) if (g.status != GoalStatus.dropped) g];
    final saved = kept.fold<int>(0, (t, g) => t + (g.savedPaise < g.targetPaise ? g.savedPaise : g.targetPaise));
    final target = kept.fold<int>(0, (t, g) => t + g.targetPaise);
    final reached = kept.where((g) => g.status == GoalStatus.done).length;
    // The bar is the larger of the two: what fits in the plan is green, the rest red.
    final scale = [data.perCyclePaise, base, 1].reduce((a, b) => a > b ? a : b);
    final fits = (data.perCyclePaise < base ? data.perCyclePaise : base) / scale;
    final big = text.headlineSmall?.copyWith(fontWeight: FontWeight.w800);
    Widget label(String s) => Text(s.toUpperCase(),
        style: TextStyle(color: p.muted, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.5));
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          label('This pay cycle'),
          const SizedBox(height: 4),
          Text.rich(TextSpan(children: [
            TextSpan(text: formatPaiseShort(data.perCyclePaise), style: big),
            TextSpan(text: '  needed', style: TextStyle(color: p.muted)),
          ])),
          const SizedBox(height: 8),
          Meter(
            parts: [(share: fits, color: p.save), if (gap > 0) (share: gap / scale, color: p.danger)],
            height: 10,
            semanticLabel: 'Goals need ${formatPaiseShort(data.perCyclePaise)} against ${formatPaiseShort(base)}',
          ),
          const SizedBox(height: 6),
          Text(
            [
              'Savings plan ${formatPaiseShort(data.plannedSavingsPaise)}',
              if (data.averageSavedPaise case final avg?) 'saved lately ${formatPaiseShort(avg)}',
            ].join(' · '),
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 16),
          label('All goals'),
          const SizedBox(height: 4),
          Text.rich(TextSpan(children: [
            TextSpan(text: formatPaiseShort(saved), style: big),
            TextSpan(text: '  of ${formatPaiseShort(target)}', style: TextStyle(color: p.muted)),
          ])),
          const SizedBox(height: 8),
          Meter(
            parts: [(share: target > 0 ? saved / target : 0.0, color: p.save)],
            height: 10,
            semanticLabel: 'Saved across all goals: ${formatPaiseShort(saved)} of ${formatPaiseShort(target)}',
          ),
          const SizedBox(height: 6),
          Text(
            '${kept.length} ${kept.length == 1 ? 'goal' : 'goals'}${reached > 0 ? ', $reached reached' : ''}',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: gap > 0 ? p.dangerSoft : p.saveSoft, borderRadius: BorderRadius.circular(12)),
            child: Text(
              gap > 0
                  ? '${formatPaiseShort(gap)} more than $against each cycle'
                      '${data.incomePaise > 0 ? ': your goals need ${(data.perCyclePaise * 100 / data.incomePaise).round()}% of your ${formatPaiseShort(data.incomePaise)} income' : ''}.'
                  : 'Your goals fit in $against, with ${formatPaiseShort(-gap)} to spare each cycle.',
              style: TextStyle(color: gap > 0 ? p.danger : p.saveText, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _Coach extends ConsumerStatefulWidget {
  const _Coach({super.key});

  @override
  ConsumerState<_Coach> createState() => _CoachState();
}

class _CoachState extends ConsumerState<_Coach> {
  ({List<String> lines, bool usedAi})? _coach;
  bool _busy = false;
  String? _error;

  Future<void> _ask() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final coach = await ref.read(repositoryProvider).goalCoach();
      if (mounted) setState(() => _coach = coach);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final coach = _coach;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 18, color: p.needText),
              const SizedBox(width: 8),
              Text('How to get there', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ],
          ),
          const SizedBox(height: 10),
          if (coach == null)
            OutlinedButton(onPressed: _busy ? null : _ask, child: Text(_busy ? 'Thinking…' : 'Get tips'))
          else ...[
            for (final line in coach.lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [Text('•  ', style: TextStyle(color: p.muted)), Expanded(child: Text(line))],
                ),
              ),
            if (coach.usedAi)
              Text('Written with AI from your own numbers.', style: text.bodySmall?.copyWith(color: p.muted)),
          ],
          if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
        ],
      ),
    );
  }
}

class _GoalCard extends ConsumerStatefulWidget {
  const _GoalCard({required this.goal, required this.crowded, required this.onEdit, this.cycleEnd});

  final Goal goal;
  final bool crowded;

  /// For "what if": plans finish at the end of a pay cycle. Null until the cycle is loaded.
  final String? cycleEnd;
  final VoidCallback onEdit;

  @override
  ConsumerState<_GoalCard> createState() => _GoalCardState();
}

class _GoalCardState extends ConsumerState<_GoalCard> {
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  // An empty box puts aside the per-cycle amount.
  int? get _toPutAside => _amount.text.trim().isEmpty
      ? (widget.goal.perCyclePaise > 0 ? widget.goal.perCyclePaise : null)
      : parseRupeesToPaise(_amount.text);

  Future<void> _putAside() async {
    final paise = _toPutAside;
    if (paise == null || _busy) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final after = await ref.read(repositoryProvider).addToGoal(widget.goal.id, paise);
      _amount.clear();
      ref.invalidate(goalsProvider);
      if (mounted && after.status == GoalStatus.done) {
        unawaited(showGoalReached(context, after));
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('${formatPaiseShort(paise)} put aside for ${widget.goal.name}.'
                '${_milestone(widget.goal.name, widget.goal.percent, after.percent)}')));
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _restore() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).setGoalState(widget.goal.id, 'restore');
      ref.invalidate(goalsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('${widget.goal.name} is back in your plan.')));
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // "Use 30 Apr 2027": moves the goal's date to when it's realistic.
  Future<void> _useRealisticDate() async {
    final g = widget.goal;
    final date = g.realisticDate;
    if (date == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).updateGoal(
          g.id,
          GoalInput(
            name: g.name,
            targetPaise: g.targetPaise,
            savedPaise: g.savedPaise,
            targetDate: date,
            priority: g.priority,
            horizon: g.horizonChosen ? g.horizon : null,
            plannedPaise: g.plannedPaise,
          ));
      ref.invalidate(goalsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${g.name} moved to ${formatDate(date)}.')));
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _realisticLine(Goal g) {
    final date = g.realisticDate;
    if (date == null) return 'At your savings plan it would take more than 50 years: try a smaller target.';
    if (g.realisticCycles >= 24) {
      return "At your savings plan it's about ${(g.realisticCycles / 12).round()} years away (${formatDate(date)}): "
          'a long-term goal, or start with a smaller target.';
    }
    return 'Extend the deadline to ${formatDate(date)}: at your savings plan it adds up to '
        '${formatPaiseShort(g.targetPaise)} by then.';
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final g = widget.goal;
    final done = g.status == GoalStatus.done;
    final dropped = g.status == GoalStatus.dropped;
    final (Color bg, Color fg, Color dot) = done || g.fit == GoalFit.fits
        ? (p.saveSoft, p.saveText, p.save)
        : g.fit == GoalFit.stretch
            ? (p.warnBg, p.text, p.warnBorder)
            : g.fit == GoalFit.outOfReach
                ? (p.dangerSoft, p.danger, p.danger)
                : (p.surface2, p.text, p.muted);
    final verdict = dropped
        ? 'Dropped${g.droppedAt == null ? '' : ' on ${formatDate(g.droppedAt!.substring(0, 10))}'}. Its money and history are kept.'
        : done
        ? (g.completedAt == null ? 'Reached. Well done!' : 'Bought on ${formatDate(g.completedAt!.substring(0, 10))}. Well done!')
        : switch (g.fit) {
            GoalFit.fits => 'Fits in your savings plan',
            GoalFit.stretch => 'A stretch: ${formatPaiseShort(g.perCyclePaise - g.fromSavingsPaise)} a cycle from wants',
            GoalFit.outOfReach => widget.crowded
                ? 'Out of reach with your other goals'
                : 'Out of reach: ${g.incomePercent}% of your income',
            null => g.status == GoalStatus.pastDue ? 'The date has passed' : 'On its way',
          };
    final date = g.realisticDate;
    final offerDate = g.fit != null &&
        g.fit != GoalFit.fits &&
        date != null &&
        g.realisticCycles < 24 &&
        date.compareTo(g.targetDate) > 0;
    Widget figure(String label, String value) => Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label.toUpperCase(),
                  style: TextStyle(color: p.muted, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.5)),
              const SizedBox(height: 2),
              Text(value, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
            ],
          ),
        );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              _Ring(percent: g.percent, done: done, label: '${g.name}: ${g.percent}% saved'),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(g.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        _Tag('${g.priority.label} priority',
                            background: g.priority == GoalPriority.high ? p.dangerSoft : p.surface2,
                            foreground: g.priority == GoalPriority.high ? p.danger : p.text2),
                        _Tag(g.horizon.label, background: p.surface2, foreground: p.text2),
                        Text('by ${formatDate(g.targetDate)}', style: TextStyle(color: p.muted, fontSize: 12)),
                      ],
                    ),
                  ],
                ),
              ),
              IconButton(tooltip: 'Change ${g.name}', icon: const Icon(Icons.edit_outlined), onPressed: widget.onEdit),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              figure('Saved', formatPaiseShort(g.savedPaise)),
              figure('Goal', formatPaiseShort(g.targetPaise)),
              figure(
                g.status == GoalStatus.pastDue ? 'Still to go' : 'Per cycle',
                done
                    ? '–'
                    : formatPaiseShort(g.status == GoalStatus.pastDue ? g.remainingPaise : g.perCyclePaise),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text.rich(
                  TextSpan(children: [
                    WidgetSpan(
                      alignment: PlaceholderAlignment.middle,
                      child: Container(
                        width: 8,
                        height: 8,
                        margin: const EdgeInsets.only(right: 8),
                        decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                      ),
                    ),
                    TextSpan(text: verdict, style: const TextStyle(fontWeight: FontWeight.w700)),
                    if (g.status == GoalStatus.active)
                      TextSpan(text: ' · ${g.cyclesLeft} ${g.cyclesLeft == 1 ? 'cycle' : 'cycles'} left'),
                  ]),
                  style: TextStyle(color: fg),
                ),
                if (g.fit != null && g.fit != GoalFit.fits && !done) ...[
                  const SizedBox(height: 4),
                  Text(_realisticLine(g), style: TextStyle(color: fg)),
                ],
                if (g.status == GoalStatus.pastDue) ...[
                  const SizedBox(height: 4),
                  Text('The date has passed: pick a new one.', style: TextStyle(color: fg)),
                ],
                if (g.plannedPaise != null && g.plannedDate != null && !done) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Your plan: ${formatPaiseShort(g.plannedPaise!)} a cycle, so ${formatPaiseShort(g.targetPaise)} '
                    'by ${formatDate(g.plannedDate!)}.',
                    style: TextStyle(color: fg),
                  ),
                ],
                if (offerDate) ...[
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy ? null : _useRealisticDate,
                    style: OutlinedButton.styleFrom(backgroundColor: p.surface),
                    child: Text('Use ${formatDate(date)}'),
                  ),
                ],
              ],
            ),
          ),
          if (g.open) ...[
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(context, 'Amount',
                        prefixText: '₹ ', hint: '${(g.perCyclePaise / 100).ceil()}'),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _putAside(),
                  ),
                ),
                const SizedBox(width: 10),
                FilledButton(
                  onPressed: _busy || _toPutAside == null ? null : _putAside,
                  child: Text(_busy
                      ? 'Adding…'
                      : _toPutAside == null
                          ? 'Put aside'
                          : 'Put aside ${formatPaiseShort(_toPutAside!)}'),
                ),
              ],
            ),
          ],
          if (g.open && widget.cycleEnd != null) ...[
            const SizedBox(height: 10),
            GoalWhatIf(goal: g, cycleEnd: widget.cycleEnd!),
          ],
          const SizedBox(height: 8),
          if (g.open)
            OutlinedButton(
              onPressed: _busy
                  ? null
                  : () async {
                      final messenger = ScaffoldMessenger.of(context);
                      final message = await showGoalActions(context, ref, g);
                      if (message != null) messenger.showSnackBar(SnackBar(content: Text(message)));
                    },
              child: const Text('Take out, bought it, drop'),
            )
          else
            OutlinedButton(
              onPressed: _busy ? null : _restore,
              child: Text(dropped ? 'Restore' : 'Back into the plan'),
            ),
          if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
          const SizedBox(height: 4),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                isScrollControlled: true,
                builder: (context) => _HistorySheet(goal: g),
              ),
              icon: const Icon(Icons.history, size: 18),
              label: const Text('History'),
            ),
          ),
        ],
      ),
    );
  }
}

/// What went into the goal and when.
class _HistorySheet extends ConsumerStatefulWidget {
  const _HistorySheet({required this.goal});

  final Goal goal;

  @override
  ConsumerState<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends ConsumerState<_HistorySheet> {
  late final Future<List<GoalContribution>> _history = ref.read(repositoryProvider).goalHistory(widget.goal.id);

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.7),
        child: FutureBuilder<List<GoalContribution>>(
          future: _history,
          builder: (context, snap) {
            final items = snap.data;
            final error = snap.error;
            return ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
              children: [
                Text('${widget.goal.name}: history',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                if (error == null && items != null && items.isNotEmpty) ...[
                  GoalProgressChart(
                      history: items, targetPaise: widget.goal.targetPaise, targetDate: widget.goal.targetDate),
                  const SizedBox(height: 12),
                ],
                if (error != null)
                  ErrorText(error is ApiException ? error.message : 'Could not load the history')
                else if (items == null)
                  const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
                else if (items.isEmpty)
                  Text('Nothing put aside yet.', style: TextStyle(color: p.muted))
                else
                  for (final c in items)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text.rich(TextSpan(children: [
                              TextSpan(text: c.label),
                              TextSpan(
                                  text: ' · ${formatDate(c.createdAt.substring(0, 10))}',
                                  style: TextStyle(color: p.muted)),
                            ])),
                          ),
                          Text(
                            '${c.amountPaise < 0 ? '−' : '+'}${formatPaiseShort(c.amountPaise.abs())}',
                            style: TextStyle(
                                fontWeight: FontWeight.w700, color: c.amountPaise < 0 ? p.danger : p.saveText),
                          ),
                        ],
                      ),
                    ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// A ring with the share saved, filling from empty the first time it's shown.
class _Ring extends StatelessWidget {
  const _Ring({required this.percent, required this.done, required this.label});

  final int percent;
  final bool done;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      label: label,
      excludeSemantics: true,
      child: SizedBox(
        width: 52,
        height: 52,
        child: FillIn(
          builder: (context, t) => Stack(
            alignment: Alignment.center,
            children: [
              SizedBox.expand(
                child: CircularProgressIndicator(
                  value: (percent.clamp(0, 100) / 100) * t,
                  strokeWidth: 5,
                  backgroundColor: p.saveSoft,
                  color: p.save,
                  strokeCap: StrokeCap.round,
                ),
              ),
              done
                  ? Icon(Icons.check, size: 20, color: p.save)
                  : Text('$percent%', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small label on a goal: its priority or term.
class _Tag extends StatelessWidget {
  const _Tag(this.label, {required this.background, required this.foreground});

  final String label;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
        child: Text(label, style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w600)),
      );
}

/// Add or change a goal (and delete one), with a live check of whether it's realistic.
class _GoalSheet extends ConsumerStatefulWidget {
  const _GoalSheet({this.goal});

  final Goal? goal;

  @override
  ConsumerState<_GoalSheet> createState() => _GoalSheetState();
}

class _GoalSheetState extends ConsumerState<_GoalSheet> {
  late final _name = TextEditingController(text: widget.goal?.name ?? '');
  late final _target = TextEditingController(text: _rupees(widget.goal?.targetPaise));
  late final _saved = TextEditingController(text: _rupees(widget.goal?.savedPaise));
  late final _planned = TextEditingController(text: _rupees(widget.goal?.plannedPaise));
  late String? _date = widget.goal?.targetDate;
  late GoalPriority _priority = widget.goal?.priority ?? GoalPriority.medium;
  // Null: follow the date.
  late GoalHorizon? _horizon = widget.goal != null && widget.goal!.horizonChosen ? widget.goal!.horizon : null;
  bool _busy = false;
  bool _confirmDelete = false;
  String? _error;
  Goal? _check;
  Timer? _debounce;
  int _asked = 0;

  static String _rupees(int? paise) {
    if (paise == null) return '';
    return paise % 100 == 0 ? '${paise ~/ 100}' : '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _name.dispose();
    _target.dispose();
    _saved.dispose();
    _planned.dispose();
    super.dispose();
  }

  GoalHorizon get _autoHorizon =>
      _date != null && _date!.compareTo(addDays(todayIst(), 365)) > 0 ? GoalHorizon.long : GoalHorizon.short;

  /// The form as a goal, or null while it isn't complete enough to check.
  GoalInput? get _input {
    final target = parseRupeesToPaise(_target.text);
    final saved = _saved.text.trim().isEmpty ? 0 : parseRupeesToPaise(_saved.text);
    final planned = _planned.text.trim().isEmpty ? null : parseRupeesToPaise(_planned.text);
    if (target == null || saved == null || (_planned.text.trim().isNotEmpty && planned == null)) return null;
    if (_date == null && planned == null) return null;
    return GoalInput(
      name: _name.text.trim(),
      targetPaise: target,
      savedPaise: saved,
      targetDate: _date,
      priority: _priority,
      horizon: _horizon,
      plannedPaise: planned,
    );
  }

  // The live check, a moment after typing stops; an older answer never replaces a newer one.
  void _changed() {
    setState(() => _error = null);
    _debounce?.cancel();
    final input = _input;
    if (input == null) {
      setState(() => _check = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 400), () async {
      final asked = ++_asked;
      try {
        final check = await ref.read(repositoryProvider).previewGoal(input, id: widget.goal?.id);
        if (mounted && asked == _asked) setState(() => _check = check);
      } on ApiException {
        if (mounted && asked == _asked) setState(() => _check = null);
      }
    });
  }

  Future<void> _pickDate() async {
    final tomorrow = parseIsoDate(addDays(todayIst(), 1));
    final current = _date == null ? null : parseIsoDate(_date!);
    final picked = await showDatePicker(
      context: context,
      initialDate: current != null && current.isAfter(tomorrow) ? current : tomorrow,
      firstDate: widget.goal == null ? tomorrow : DateTime.utc(2000),
      lastDate: tomorrow.add(const Duration(days: 365 * 30)),
    );
    if (picked != null) {
      _date = isoDate(DateTime.utc(picked.year, picked.month, picked.day));
      _changed();
    }
  }

  Future<void> _save() async {
    final input = _input;
    final problem = _name.text.trim().isEmpty
        ? 'Enter a name'
        : parseRupeesToPaise(_target.text) == null
            ? 'Enter the amount you need'
            : input == null
                ? 'Choose the date you need it by, or how much you can put aside each cycle'
                : null;
    if (problem != null || input == null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repository = ref.read(repositoryProvider);
    try {
      final goal = widget.goal;
      if (goal == null) {
        await repository.createGoal(input);
        if (mounted) Navigator.of(context).pop(true);
      } else {
        final saved = await repository.updateGoal(goal.id, input);
        final reached = saved.status == GoalStatus.done && goal.status != GoalStatus.done;
        if (mounted) Navigator.of(context).pop(reached ? saved : true);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    setState(() => _busy = true);
    try {
      await ref.read(repositoryProvider).deleteGoal(widget.goal!.id);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _busy = false;
        });
      }
    }
  }

  Widget _checkCard(BuildContext context, Goal g) {
    final p = Palette.of(context);
    final (bg, fg) = switch (g.fit) {
      GoalFit.fits => (p.saveSoft, p.saveText),
      GoalFit.stretch => (p.warnBg, p.text),
      _ => (p.dangerSoft, p.danger),
    };
    final verdict = switch (g.fit) {
      GoalFit.fits => 'Fits in your savings plan.',
      GoalFit.stretch =>
        'A stretch: ${formatPaiseShort(g.perCyclePaise - g.fromSavingsPaise)} a cycle would come out of wants.',
      _ => 'Not realistic on your income.',
    };
    final realistic = g.realisticDate;
    return Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text.rich(
              TextSpan(children: [
                TextSpan(
                    text: '${formatPaiseShort(g.perCyclePaise)} a cycle by ${formatDate(g.targetDate)} ',
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                TextSpan(text: '(${g.incomePercent}% of your income). $verdict'),
              ]),
              style: TextStyle(color: fg),
            ),
            if (g.plannedPaise != null && g.plannedDate != null) ...[
              const SizedBox(height: 6),
              Text(
                  "At your ${formatPaiseShort(g.plannedPaise!)} a cycle you'll have ${formatPaiseShort(g.targetPaise)} "
                  'by ${formatDate(g.plannedDate!)}.',
                  style: TextStyle(color: fg)),
            ],
            if (g.fit != GoalFit.fits && realistic != null) ...[
              const SizedBox(height: 6),
              Text(
                  'Extend the deadline to ${formatDate(realistic)}: putting your savings plan into your goals '
                  '(${g.priority == GoalPriority.high ? 'this one first' : 'higher priority and sooner ones first'}), '
                  'it adds up to ${formatPaiseShort(g.targetPaise)} by then.',
                  style: TextStyle(color: fg)),
              if (realistic.compareTo(g.targetDate) > 0) ...[
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () {
                    _date = realistic;
                    _changed();
                  },
                  child: Text('Use ${formatDate(realistic)}'),
                ),
              ],
            ],
            if (g.fit != GoalFit.fits && realistic == null) ...[
              const SizedBox(height: 6),
              Text('At your savings plan it would take more than 50 years: try a smaller target.',
                  style: TextStyle(color: fg)),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final editing = widget.goal != null;
    final check = _check;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(editing ? 'Change goal' : 'New goal', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            if (!editing)
              if (ref.watch(goalsProvider).value case final overview? when overview.incomePaise > 0) ...[
                Text('Start from', style: TextStyle(color: p.muted, fontSize: 13)),
                const SizedBox(height: 6),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final t in goalTemplates(overview, todayIst()))
                    ActionChip(
                      label: Text(t.label),
                      onPressed: () {
                        _name.text = t.label;
                        _target.text = '${t.targetPaise ~/ 100}';
                        _planned.clear();
                        setState(() {
                          _date = t.targetDate;
                          _priority = t.priority;
                          _horizon = t.horizon;
                        });
                        _changed();
                      },
                    ),
                ]),
                const SizedBox(height: 4),
                Text('Sized to your income; change anything before saving.', style: TextStyle(color: p.muted, fontSize: 12)),
                const SizedBox(height: 12),
              ],
            TextField(
              controller: _name,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              decoration: fieldDecoration(context, 'What for?', hint: 'Goa trip'),
            ),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _target,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(context, 'Amount you need', prefixText: '₹ '),
                    onChanged: (_) => _changed(),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _saved,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(context, 'Saved so far', prefixText: '₹ ', hint: '0'),
                    onChanged: (_) => _changed(),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickDate,
              icon: const Icon(Icons.event_outlined),
              label: Text(_date == null ? 'Need it by… (optional with a plan)' : 'Need it by ${formatDate(_date!)}'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _planned,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration(context, 'I can put aside each cycle (optional)',
                  prefixText: '₹ ', helper: 'Leave the date empty and Fifty30 works out when you\'ll get there.'),
              onChanged: (_) => _changed(),
            ),
            const SizedBox(height: 12),
            Text('Priority', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<GoalPriority>(
              segments: [for (final pr in GoalPriority.values) ButtonSegment(value: pr, label: Text(pr.label))],
              selected: {_priority},
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                _priority = v.first;
                _changed();
              },
            ),
            const SizedBox(height: 12),
            Text('Term', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            SegmentedButton<GoalHorizon>(
              segments: [for (final h in GoalHorizon.values) ButtonSegment(value: h, label: Text(h.label))],
              selected: {_horizon ?? _autoHorizon},
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                _horizon = v.first;
                _changed();
              },
            ),
            if (_horizon == null) ...[
              const SizedBox(height: 4),
              Text('Set from the date: within a year is short term.', style: TextStyle(color: p.muted)),
            ],
            if (check != null) ...[const SizedBox(height: 12), _checkCard(context, check)],
            if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : (editing ? 'Save changes' : 'Save goal')),
            ),
            if (editing) ...[
              const SizedBox(height: 8),
              _confirmDelete
                  ? FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: p.danger),
                      onPressed: _busy ? null : _delete,
                      child: Text('Delete ${widget.goal!.name}'),
                    )
                  : TextButton(
                      onPressed: _busy ? null : () => setState(() => _confirmDelete = true),
                      child: const Text('Delete goal'),
                    ),
            ],
          ],
        ),
      ),
    );
  }
}

/// " Halfway to Laptop!" when putting money in takes a goal past 25%, 50% or 75%.
String _milestone(String name, int before, int after) {
  for (final (step, words) in const [
    (75, 'Three quarters of the way to'),
    (50, 'Halfway to'),
    (25, 'A quarter of the way to'),
  ]) {
    if (before < step && after >= step) return ' $words $name!';
  }
  return '';
}

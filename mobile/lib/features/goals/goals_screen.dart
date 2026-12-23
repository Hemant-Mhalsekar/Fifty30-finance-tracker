import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/meter.dart';

/// Saving goals: "Goa trip, ₹40,000 by May". Fifty30 works out what to put aside each pay cycle and
/// compares it with the savings plan and what was actually saved; "Get tips" asks the coach.
class GoalsScreen extends ConsumerWidget {
  const GoalsScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, [Goal? goal]) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _GoalSheet(goal: goal),
    );
    if (changed == true) ref.invalidate(goalsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final goals = ref.watch(goalsProvider);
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
                  AppCard(
                    child: Text(
                      'Saving up for a trip, a phone or an emergency fund? Add a goal with the amount and the date, '
                      'and Fifty30 works out how much to put aside each pay cycle.',
                      style: TextStyle(color: p.muted),
                    ),
                  )
                else ...[
                  _Overview(data: data),
                  const SizedBox(height: 12),
                  if (data.goals.any((g) => g.status != GoalStatus.done)) ...[
                    _Coach(key: ValueKey(data.perCyclePaise)),
                    const SizedBox(height: 12),
                  ],
                ],
                for (final goal in data.goals) ...[
                  _GoalCard(
                    goal: goal,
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
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Your goals need each pay cycle', style: TextStyle(color: p.muted)),
          Text(formatPaiseShort(data.perCyclePaise),
              style: text.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800, color: data.perCyclePaise > base ? p.danger : null)),
          Text(
            [
              'Savings plan ${formatPaiseShort(data.plannedSavingsPaise)}',
              if (data.averageSavedPaise case final avg?) 'saved on average lately ${formatPaiseShort(avg)}',
            ].join(' · '),
            style: TextStyle(color: p.muted),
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
  const _GoalCard({required this.goal, required this.crowded, required this.onEdit});

  final Goal goal;
  final bool crowded;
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
      await ref.read(repositoryProvider).addToGoal(widget.goal.id, paise);
      _amount.clear();
      ref.invalidate(goalsProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('${formatPaiseShort(paise)} put aside for ${widget.goal.name}.')));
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
      await ref.read(repositoryProvider).updateGoal(g.id, g.name, g.targetPaise, g.savedPaise, date);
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
    return "At your savings plan it's realistic by ${formatDate(date)}.";
  }

  Widget _verdict(BuildContext context, Goal g) {
    final p = Palette.of(context);
    final stretch = g.fit == GoalFit.stretch;
    final title = stretch
        ? 'A stretch.'
        : widget.crowded
            ? 'Out of reach with your other goals.'
            : 'Out of reach on your income.';
    final reason = stretch
        ? '${formatPaiseShort(g.perCyclePaise - g.fromSavingsPaise)} a cycle would come out of wants.'
        : widget.crowded
            ? 'Goals due sooner use your savings plan first.'
            : 'It needs ${g.incomePercent}% of your income each cycle.';
    final date = g.realisticDate;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: stretch ? p.warnBg : p.dangerSoft,
        border: stretch ? Border.all(color: p.warnBorder) : null,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(children: [
              TextSpan(text: '$title ', style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: '$reason ${_realisticLine(g)}'),
            ]),
            style: TextStyle(color: stretch ? p.text : p.danger),
          ),
          if (date != null && g.realisticCycles < 24 && date.compareTo(g.targetDate) > 0) ...[
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: _busy ? null : _useRealisticDate,
              child: Text('Use ${formatDate(date)}'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final g = widget.goal;
    final plan = switch (g.status) {
      GoalStatus.done => 'Reached. Well done!',
      GoalStatus.pastDue => 'The date has passed with ${formatPaiseShort(g.remainingPaise)} to go.',
      GoalStatus.active =>
        'Put aside ${formatPaiseShort(g.perCyclePaise)} each pay cycle (${g.cyclesLeft} ${g.cyclesLeft == 1 ? 'cycle' : 'cycles'} left).',
    };
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(g.name, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
              Text('by ${formatDate(g.targetDate)}', style: TextStyle(color: p.muted)),
              IconButton(tooltip: 'Change ${g.name}', icon: const Icon(Icons.edit_outlined), onPressed: widget.onEdit),
            ],
          ),
          const SizedBox(height: 6),
          Meter(
            parts: [(share: g.percent / 100, color: p.save)],
            semanticLabel: '${g.name}: ${g.percent}% saved',
          ),
          const SizedBox(height: 8),
          Text('${formatPaiseShort(g.savedPaise)} of ${formatPaiseShort(g.targetPaise)} · ${g.percent}%',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Text(plan, style: TextStyle(color: g.status == GoalStatus.pastDue ? p.danger : p.muted)),
          if (g.fit == GoalFit.fits && g.status == GoalStatus.active) ...[
            const SizedBox(height: 4),
            Text('Fits in your savings plan.', style: TextStyle(color: p.saveText, fontWeight: FontWeight.w600)),
          ],
          if (g.fit == GoalFit.stretch || g.fit == GoalFit.outOfReach) ...[
            const SizedBox(height: 10),
            _verdict(context, g),
          ],
          if (g.status != GoalStatus.done) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _amount,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(context, 'Put aside',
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
          if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
        ],
      ),
    );
  }
}

/// Add or change a goal (and delete one).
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
  late String? _date = widget.goal?.targetDate;
  bool _busy = false;
  bool _confirmDelete = false;
  String? _error;

  static String _rupees(int? paise) {
    if (paise == null) return '';
    return paise % 100 == 0 ? '${paise ~/ 100}' : '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _saved.dispose();
    super.dispose();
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
    if (picked != null) setState(() => _date = isoDate(DateTime.utc(picked.year, picked.month, picked.day)));
  }

  Future<void> _save() async {
    final target = parseRupeesToPaise(_target.text);
    final saved = _saved.text.trim().isEmpty ? 0 : parseRupeesToPaise(_saved.text);
    final problem = _name.text.trim().isEmpty
        ? 'Enter a name'
        : target == null
            ? 'Enter the amount you need'
            : saved == null
                ? 'Enter what you have saved so far, or leave it empty'
                : _date == null
                    ? 'Choose the date you need it by'
                    : null;
    if (problem != null || target == null || saved == null || _date == null) {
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
        await repository.createGoal(_name.text.trim(), target, saved, _date!);
      } else {
        await repository.updateGoal(goal.id, _name.text.trim(), target, saved, _date!);
      }
      if (mounted) Navigator.of(context).pop(true);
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

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final editing = widget.goal != null;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(editing ? 'Change goal' : 'New goal', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              maxLength: 60,
              textCapitalization: TextCapitalization.sentences,
              decoration: fieldDecoration(context, 'What for?', hint: 'Goa trip'),
            ),
            TextField(
              controller: _target,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration(context, 'Amount you need', prefixText: '₹ '),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _saved,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration(context, 'Saved so far', prefixText: '₹ ', hint: '0'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _pickDate,
              icon: const Icon(Icons.event_outlined),
              label: Text(_date == null ? 'Need it by…' : 'Need it by ${formatDate(_date!)}'),
            ),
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
                      style: FilledButton.styleFrom(backgroundColor: Palette.of(context).danger),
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

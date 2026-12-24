import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/budget.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../data/offline_queue.dart';
import '../../state/data.dart';
import '../../state/device_prefs.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';
import '../../widgets/cycle_summary_card.dart';
import '../../widgets/expense_row.dart';
import '../../widgets/meter.dart';
import '../../widgets/no_spend_streak_card.dart';
import '../add/add_expense_screen.dart';

/// Home: what you can spend today, the three buckets, payments due, and recent expenses.
class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  // How many days into a cycle the last cycle's summary stays on Home.
  static const _summaryDays = 7;

  Future<void> _refresh(WidgetRef ref) async {
    await ref.read(pendingProvider.notifier).sync();
    refreshAll(ref);
    await ref.read(reportProvider.future);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const SizedBox.shrink();
    final me = session.me;
    final name = me.showName ? firstName(me.name) : null;
    final report = ref.watch(reportProvider);
    final pending = ref.watch(pendingProvider);
    final text = Theme.of(context).textTheme;

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _refresh(ref),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
          children: [
            Text(name == null ? greeting() : '${greeting()}, $name',
                style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            if (report.value case final r?)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('Pay cycle ${formatDate(r.cycle.periodStart)} – ${formatDate(r.cycle.periodEnd)}',
                    style: TextStyle(color: Palette.of(context).muted)),
              ),
            const SizedBox(height: 16),
            if (session.flash != null) ...[
              _Flash(message: session.flash!),
              const SizedBox(height: 12),
            ],
            if (pending.isNotEmpty) ...[
              _PendingCard(items: pending),
              const SizedBox(height: 12),
            ],
            ...report.when<List<Widget>>(
              data: (r) => [
                if (!r.cycle.salaryConfirmed) ...[_SalaryCheck(cycle: r.cycle), const SizedBox(height: 12)],
                _TodayCard(report: r),
                const SizedBox(height: 12),
                _BucketRows(report: r),
                _CategoryLimitAlerts(report: r),
                // Below the budget, so the figures that matter stay on the first screen.
                const _FirstTips(topGap: 12),
                const NoSpendStreakCard(),
                // The first week of a new cycle: how the last one went.
                if (r.daysElapsed <= _summaryDays) const CycleSummaryCard(topGap: 12),
              ],
              loading: () => [
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ],
              error: (e, _) => [
                _LoadError(message: e.toString(), onRetry: () => refreshAll(ref)),
              ],
            ),
            const SizedBox(height: 12),
            const _DueRecurring(),
            const _RecentExpenses(),
          ],
        ),
      ),
    );
  }
}

class _Flash extends ConsumerWidget {
  const _Flash({required this.message});

  final String message;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      color: Palette.of(context).saveSoft,
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      child: Row(
        children: [
          Expanded(child: Text(message)),
          TextButton(onPressed: () => ref.read(sessionProvider.notifier).dismissFlash(), child: const Text('OK')),
        ],
      ),
    );
  }
}

class _LoadError extends StatelessWidget {
  const _LoadError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ErrorText(message),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

/// The black card at the top of Home, like the website's. Its eye hides this card's amounts only.
class _TodayCard extends ConsumerWidget {
  const _TodayCard({required this.report});

  final CycleReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final hidden = ref.watch(devicePrefsProvider.select((d) => d.hideCardAmounts));
    String money(int paise) => hidden ? hiddenAmount : formatPaiseShort(paise);
    final text = Theme.of(context).textTheme;
    final budget = report.needs.allocatedPaise + report.wants.allocatedPaise;
    final left = report.needs.remainingPaise + report.wants.remainingPaise;
    final daysLeft = report.daysRemaining + 1;
    final status = paceStatus(report);
    final (pillBg, pillFg) = switch (status.tone) {
      Tone.good => (p.saveSoft, p.saveText),
      Tone.warn => (p.warnBg, p.text),
      Tone.bad => (p.dangerSoft, p.danger),
    };
    return AppCard(
      color: p.hero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('You can spend today',
                    style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: p.heroMuted)),
              ),
              Pill(status.label, background: pillBg, foreground: pillFg),
              const HideAmountsButton(),
            ],
          ),
          const SizedBox(height: 8),
          Text(money(dailyAllowancePaise(report)),
              style: text.displaySmall
                  ?.copyWith(fontWeight: FontWeight.w800, color: left < 0 ? const Color(0xFFFF8A80) : p.heroText)),
          const SizedBox(height: 4),
          Text(
            left < 0
                ? 'Over your needs and wants plan by ${money(-left)}'
                : '${money(left)} of ${money(budget)} left for needs and wants, '
                    '$daysLeft ${daysLeft == 1 ? 'day' : 'days'} to go',
            style: TextStyle(color: left < 0 ? const Color(0xFFFF8A80) : p.heroMuted),
          ),
          const SizedBox(height: 14),
          Meter(
            height: 10,
            track: const Color(0xFF333338),
            semanticLabel: 'Needs ${money(report.needs.spentPaise)} and wants '
                '${money(report.wants.spentPaise)} spent of ${money(budget)}',
            parts: [
              (share: budget > 0 ? report.needs.spentPaise / budget : 0.0, color: p.need),
              (share: budget > 0 ? report.wants.spentPaise / budget : 0.0, color: p.want),
            ],
          ),
        ],
      ),
    );
  }
}

/// Categories at 80% or more of their own limit ("Dining: 83% of its ₹3,000 limit used").
class _CategoryLimitAlerts extends ConsumerWidget {
  const _CategoryLimitAlerts({required this.report});

  final CycleReport report;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final alerts = categoryAlerts(report, ref.watch(categoriesProvider).value ?? const []);
    if (alerts.isEmpty) return const SizedBox.shrink();
    final p = Palette.of(context);
    final daysLeft = report.daysRemaining + 1;
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Semantics(
        container: true,
        label: 'Category limits',
        child: Column(
          children: [
            for (final a in alerts)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: a.level == AlertLevel.reached ? p.dangerSoft : p.warnBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: a.level == AlertLevel.reached ? p.danger : p.warnBorder),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 18, color: a.level == AlertLevel.reached ? p.danger : p.wantText),
                    const SizedBox(width: 8),
                    Expanded(child: Text(categoryAlertText(a, daysLeft), style: const TextStyle(fontSize: 14))),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BucketRows extends StatelessWidget {
  const _BucketRows({required this.report});

  final CycleReport report;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    Widget bucket(String name, BudgetLine line, Color color) {
      final level = alertLevel(line.spentPaise, line.allocatedPaise);
      final note = line.remainingPaise < 0
          ? '${formatPaiseShort(-line.remainingPaise)} over'
          : '${formatPaiseShort(line.remainingPaise)} left';
      return _Row(
        name: name,
        color: color,
        amount: '${formatPaiseShort(line.spentPaise)} of ${formatPaiseShort(line.allocatedPaise)}',
        note: note,
        noteColor: level == AlertLevel.reached
            ? p.danger
            : level == AlertLevel.near
                ? p.wantText
                : p.muted,
        share: line.allocatedPaise > 0 ? line.spentPaise / line.allocatedPaise : 0.0,
        badge: switch (level) {
          AlertLevel.reached => 'Limit reached',
          AlertLevel.near => '${percentOf(line.spentPaise, line.allocatedPaise)}% used',
          null => null,
        },
      );
    }

    final saved = report.savedPaise;
    final planned = report.plannedSavingsPaise;
    return AppCard(
      child: Column(
        children: [
          bucket('Needs', report.needs, p.need),
          const Divider(height: 24),
          bucket('Wants', report.wants, p.want),
          const Divider(height: 24),
          _Row(
            name: 'Savings',
            color: p.save,
            amount: '${formatPaiseShort(saved)} of ${formatPaiseShort(planned)}',
            note: saved < 0
                ? 'Deficit of ${formatPaiseShort(-saved)}'
                : report.investedPaise > 0
                    ? '${formatPaiseShort(report.investedPaise)} invested'
                    : 'If you stop spending now',
            noteColor: saved < 0 ? p.danger : p.muted,
            share: planned > 0 && saved > 0 ? saved / planned : 0.0,
          ),
        ],
      ),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({
    required this.name,
    required this.color,
    required this.amount,
    required this.note,
    required this.noteColor,
    required this.share,
    this.badge,
  });

  final String name;
  final Color color;
  final String amount;
  final String note;
  final Color noteColor;
  final double share;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      container: true,
      label: '$name: $amount, $note${badge == null ? '' : ', $badge'}',
      excludeSemantics: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Text(name, style: const TextStyle(fontWeight: FontWeight.w700)),
              if (badge != null) ...[
                const SizedBox(width: 8),
                Pill(badge!, background: p.warnBg, foreground: noteColor),
              ],
              const SizedBox(width: 12),
              // Takes the rest of the row and wraps when it must (large text sizes), never overflows.
              Expanded(
                child: Text(amount, textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w600)),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Meter(parts: [(share: share, color: color)]),
          const SizedBox(height: 6),
          Text(note, style: TextStyle(color: noteColor, fontSize: 13)),
        ],
      ),
    );
  }
}

/// "New cycle: did your salary change?" until it is answered.
class _SalaryCheck extends ConsumerStatefulWidget {
  const _SalaryCheck({required this.cycle});

  final Cycle cycle;

  @override
  ConsumerState<_SalaryCheck> createState() => _SalaryCheckState();
}

class _SalaryCheckState extends ConsumerState<_SalaryCheck> {
  bool _changing = false;
  bool _busy = false;
  String? _error;
  final _salary = TextEditingController();

  @override
  void dispose() {
    _salary.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      refreshAll(ref);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final repository = ref.read(repositoryProvider);
    return AppCard(
      color: Palette.of(context).needSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('New cycle: did your salary change?', style: TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text('Last cycle it was ${formatPaiseShort(widget.cycle.salaryPaise)}.'),
          const SizedBox(height: 12),
          if (_changing) ...[
            TextField(
              controller: _salary,
              autofocus: true,
              decoration: fieldDecoration(context, 'New take-home salary', prefixText: '₹ '),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: _busy
                  ? null
                  : () {
                      final paise = parseRupeesToPaise(_salary.text);
                      if (paise == null || paise < 100 || paise > 1000000000) {
                        setState(() => _error = 'Enter a salary between ₹1 and ₹1,00,00,000');
                        return;
                      }
                      _run(() => repository.changeSalary(paise));
                    },
              child: const Text('Save salary'),
            ),
          ] else
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : () => _run(repository.confirmSalary),
                    child: const Text('No, same'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => setState(() => _changing = true),
                    child: const Text('Yes, it changed'),
                  ),
                ),
              ],
            ),
          if (_error != null) ...[const SizedBox(height: 10), ErrorText(_error!)],
        ],
      ),
    );
  }
}

class _PendingCard extends ConsumerWidget {
  const _PendingCard({required this.items});

  final List<PendingExpense> items;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final waiting = items.where((i) => i.error == null).length;
    final controller = ref.read(pendingProvider.notifier);
    return AppCard(
      color: p.warnBg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.cloud_off_outlined, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  waiting > 0
                      ? '$waiting ${waiting == 1 ? 'expense is' : 'expenses are'} saved on this phone and will be sent when the server is reachable.'
                      : 'Some expenses could not be saved.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          for (final item in items) ...[
            const SizedBox(height: 10),
            Text('${item.expense.description} · ${formatPaiseShort(item.expense.amountPaise)} · ${item.categoryName}'),
            if (item.error != null) ...[
              const SizedBox(height: 4),
              ErrorText(item.error!),
              Row(
                children: [
                  TextButton(onPressed: () => controller.retry(item.clientId), child: const Text('Try again')),
                  TextButton(onPressed: () => controller.discard(item.clientId), child: const Text('Discard')),
                ],
              ),
            ],
          ],
        ],
      ),
    );
  }
}

/// Recurring payments waiting for an answer: Add logs it at the usual amount, Skip moves on.
class _DueRecurring extends ConsumerStatefulWidget {
  const _DueRecurring();

  @override
  ConsumerState<_DueRecurring> createState() => _DueRecurringState();
}

class _DueRecurringState extends ConsumerState<_DueRecurring> {
  String? _busyId;
  String? _error;

  Future<void> _answer(RecurringExpense item, bool add) async {
    setState(() {
      _busyId = item.id;
      _error = null;
    });
    final repository = ref.read(repositoryProvider);
    try {
      add ? await repository.confirmRecurring(item) : await repository.skipRecurring(item);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      refreshAll(ref);
      if (mounted) setState(() => _busyId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final due = ref.watch(recurringProvider).value?.where((r) => r.due && !r.paused).toList() ?? const [];
    if (due.isEmpty && _error == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Payments due', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            for (final item in due) ...[
              const SizedBox(height: 12),
              Text(item.description, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text('${formatPaise(item.amountPaise)} · due ${formatDate(item.nextDueDate)}', style: TextStyle(color: p.muted)),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _busyId != null ? null : () => _answer(item, true),
                      child: Text(_busyId == item.id ? 'Saving…' : 'Add'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busyId != null ? null : () => _answer(item, false),
                      child: const Text('Skip'),
                    ),
                  ),
                ],
              ),
            ],
            if (_error != null) ...[const SizedBox(height: 10), ErrorText(_error!)],
          ],
        ),
      ),
    );
  }
}

class _RecentExpenses extends ConsumerWidget {
  const _RecentExpenses();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recent = ref.watch(recentExpensesProvider).value;
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    if (recent == null) return const SizedBox.shrink();
    final names = {for (final c in categories) c.id: c.name};
    return AppCard(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Recent', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (recent.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('No expenses logged yet.', style: TextStyle(color: Palette.of(context).muted)),
            ),
          for (final e in recent.take(5)) ExpenseRow(expense: e, categoryName: names[e.categoryId] ?? 'Category'),
        ],
      ),
    );
  }
}

/// The eye on Home's top card: hides or shows that card's amounts, on this phone.
class HideAmountsButton extends ConsumerWidget {
  const HideAmountsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final hidden = ref.watch(devicePrefsProvider.select((d) => d.hideCardAmounts));
    return IconButton(
      tooltip: hidden ? 'Show amounts' : 'Hide amounts',
      isSelected: hidden,
      color: p.heroMuted,
      selectedIcon: Icon(Icons.visibility_off_outlined, color: p.heroText),
      icon: const Icon(Icons.visibility_outlined),
      onPressed: () =>
          ref.read(devicePrefsProvider.notifier).update((d) => d.copyWith(hideCardAmounts: !hidden)),
    );
  }
}

/// Three short hints for a new account; gone for good on this phone after "Got it".
class _FirstTips extends ConsumerWidget {
  const _FirstTips({this.topGap = 0});

  final double topGap;

  static const _tips = [
    ('Log what you spend.', 'It takes a few seconds.', '/add', 'Add expense'),
    ('Type or say it.', 'Smart add turns "250 for groceries" into an expense.', '/smart-add', 'Try it'),
    ('Save for something.', 'Fifty30 works out what to put aside each pay cycle.', '/goals', 'Add a goal'),
  ];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dismissed = ref.watch(devicePrefsProvider.select((p) => p.tipsDismissed));
    final recent = ref.watch(recentExpensesProvider).value;
    // Only while the account is new: someone with plenty of expenses knows their way around.
    if (dismissed || recent == null || recent.length >= 10) return const SizedBox.shrink();
    final p = Palette.of(context);
    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text('Getting started', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                ),
                TextButton(
                  onPressed: () => ref.read(devicePrefsProvider.notifier).update((p) => p.copyWith(tipsDismissed: true)),
                  child: const Text('Got it'),
                ),
              ],
            ),
            for (final (title, body, path, action) in _tips)
              Container(
                margin: const EdgeInsets.only(top: 8),
                padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
                // Large text: the button goes under the tip instead of beside it.
                child: Builder(builder: (context) {
                  final tip = Text.rich(TextSpan(children: [
                    TextSpan(text: '$title ', style: const TextStyle(fontWeight: FontWeight.w700)),
                    TextSpan(text: body),
                  ]));
                  final button = TextButton(
                    onPressed: () => path == '/add' ? showAddExpenseSheet(context) : context.push(path),
                    child: Text(action),
                  );
                  return largeText(context)
                      ? Column(crossAxisAlignment: CrossAxisAlignment.start, children: [tip, button])
                      : Row(children: [Expanded(child: tip), button]);
                }),
              ),
          ],
        ),
      ),
    );
  }
}

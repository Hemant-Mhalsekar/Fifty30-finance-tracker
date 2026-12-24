import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/subscriptions.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/card_header.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/meter.dart';
import '../../widgets/type_style.dart';

const _every = {Frequency.weekly: 'a week', Frequency.monthly: 'a month', Frequency.yearly: 'a year'};

/// Every recurring want with what it costs in a year, so the small monthly ones add up.
class SubscriptionsScreen extends ConsumerWidget {
  const SubscriptionsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final recurring = ref.watch(recurringProvider);
    final categories = ref.watch(allCategoriesProvider).value ?? const <Category>[];
    // Only for "x% of your Wants plan"; the screen works without it.
    final plan = ref.watch(reportProvider).value?.cycle.wantsPaise ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('Subscriptions')),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(recurringProvider);
            await ref.read(recurringProvider.future);
          },
          child: recurring.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(padding: const EdgeInsets.all(20), children: [ErrorText(e.toString())]),
            data: (items) {
              final s = subscriptions(items, categories);
              final intro = Text(
                'Recurring wants, like streaming, apps and the gym. Rent, EMIs and SIPs are not counted here.',
                style: TextStyle(color: p.muted),
              );
              if (s.active.isEmpty && s.paused.isEmpty) {
                return ListView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                  children: [
                    intro,
                    const SizedBox(height: 16),
                    EmptyState(
                      emoji: '📺',
                      title: 'No subscriptions yet',
                      body: 'Add a recurring expense in a Wants category, like Netflix every month, and it shows '
                          'here with its yearly cost.',
                      action: 'Add a recurring expense',
                      onAction: () => context.pushReplacement('/recurring'),
                    ),
                  ],
                );
              }
              final share = plan > 0 ? (s.monthlyPaise * 100 / plan).round() : 0;
              final biggest = s.active.isEmpty ? null : s.active.first;
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  intro,
                  const SizedBox(height: 16),
                  AppCard(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('You pay for these each year', style: TextStyle(color: p.muted)),
                        const SizedBox(height: 2),
                        Text(formatPaiseShort(s.yearlyPaise),
                            style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
                        const SizedBox(height: 6),
                        Text(
                          'About ${formatPaiseShort(s.monthlyPaise)} a month'
                          '${share > 0 ? ', $share% of your Wants plan' : ''}.'
                          '${biggest != null && s.active.length > 1 ? ' The biggest is ${biggest.item.description} at '
                              '${formatPaiseShort(biggest.yearlyPaise)} a year.' : ''}',
                        ),
                      ],
                    ),
                  ),
                  if (s.active.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _Group(title: 'Running', rows: s.active, max: biggest!.yearlyPaise),
                  ],
                  if (s.paused.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    _Group(title: 'Paused', hint: 'Not counted in the total.', rows: s.paused, max: 0),
                  ],
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: () => context.pushReplacement('/recurring'),
                    child: const Text('Change, pause or stop one in Recurring payments'),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.rows, required this.max, this.hint});

  final String title;
  final String? hint;
  final List<Subscription> rows;
  final int max;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final want = typeStyle(context, BudgetType.want);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          CardHeader(title: title, subtitle: hint, bottomGap: 0),
          for (final s in rows)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Row(
                children: [
                  s.category?.emoji != null
                      ? EmojiBadge(emoji: s.category!.emoji!, background: want.soft)
                      : TypeBadge(background: want.soft, foreground: want.text, icon: want.icon),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(s.item.description, style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text(
                          '${formatPaiseShort(s.item.amountPaise)} ${_every[s.item.schedule.frequency]}'
                          '${s.item.paused ? '' : ' · next ${formatDate(s.item.nextDueDate)}'}',
                          style: TextStyle(color: p.muted, fontSize: 13),
                        ),
                        if (max > 0) ...[
                          const SizedBox(height: 6),
                          Meter(height: 4, parts: [(share: s.yearlyPaise / max, color: want.color)]),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(formatPaiseShort(s.yearlyPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                      Text('a year', style: TextStyle(color: p.muted, fontSize: 12)),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

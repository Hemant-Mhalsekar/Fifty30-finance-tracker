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

/// Every recurring want with what it costs in a year, so the small monthly ones add up: totals,
/// filters, what's coming up and the cost by category, like the website.
class SubscriptionsScreen extends ConsumerStatefulWidget {
  const SubscriptionsScreen({super.key});

  @override
  ConsumerState<SubscriptionsScreen> createState() => _SubscriptionsScreenState();
}

const _filterLabels = {
  SubsFilter.all: 'All',
  SubsFilter.monthly: 'Monthly',
  SubsFilter.yearly: 'Yearly',
  SubsFilter.weekly: 'Weekly',
  SubsFilter.paused: 'Paused',
};
const _sortLabels = {SubsSort.cost: 'Costliest first', SubsSort.next: 'Due soonest', SubsSort.name: 'A to Z'};

class _SubscriptionsScreenState extends ConsumerState<SubscriptionsScreen> {
  SubsFilter _filter = SubsFilter.all;
  SubsSort _sort = SubsSort.cost;
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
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
                      icon: Icons.event_repeat_outlined,
                      title: 'No subscriptions yet',
                      body: 'Add a recurring expense in a Wants category, like Netflix every month, and it shows '
                          'here with its yearly cost.',
                      action: 'Add a recurring expense',
                      onAction: () => context.pushReplacement('/recurring'),
                    ),
                  ],
                );
              }
              final today = todayIst();
              final share = plan > 0 ? (s.monthlyPaise * 100 / plan).round() : 0;
              final next = comingUp(s, today, addDays(today, 365)).firstOrNull;
              final soon = comingUp(s, today, addDays(today, 30));
              final groups = byCategory(s);
              final counts = filterCounts(s);
              final rows = shownSubscriptions(s, _filter, _sort, _search.text);
              final max = s.active.isEmpty ? 0 : s.active.first.yearlyPaise;
              return ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                children: [
                  intro,
                  const SizedBox(height: 16),
                  // The year, dark like Home's top card, with the month, plan share and next payment.
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(color: p.hero, borderRadius: BorderRadius.circular(20)),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('You pay for these each year', style: TextStyle(color: p.heroMuted)),
                        const SizedBox(height: 4),
                        Text(formatPaiseShort(s.yearlyPaise),
                            style: Theme.of(context)
                                .textTheme
                                .headlineMedium
                                ?.copyWith(fontWeight: FontWeight.w800, color: p.heroText)),
                        const SizedBox(height: 14),
                        Wrap(
                          spacing: 24,
                          runSpacing: 12,
                          children: [
                            _HeroFigure(label: 'Per month', value: formatPaiseShort(s.monthlyPaise)),
                            if (share > 0) _HeroFigure(label: 'Of your Wants plan', value: '$share%'),
                            if (next != null)
                              _HeroFigure(
                                label: 'Next: ${next.item.description}',
                                value: '${formatPaiseShort(next.item.amountPaise)} · ${formatDate(next.item.nextDueDate)}',
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (final f in SubsFilter.values)
                          Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text('${_filterLabels[f]} ${counts[f]}'),
                              selected: _filter == f,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _filter = f),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _search,
                          decoration: fieldDecoration(context, 'Search').copyWith(prefixIcon: const Icon(Icons.search)),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      PopupMenuButton<SubsSort>(
                        tooltip: 'Sort',
                        initialValue: _sort,
                        onSelected: (v) => setState(() => _sort = v),
                        itemBuilder: (context) => [
                          for (final v in SubsSort.values) PopupMenuItem(value: v, child: Text(_sortLabels[v]!)),
                        ],
                        child: Container(
                          constraints: const BoxConstraints(minHeight: 48),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.sort, size: 18),
                            const SizedBox(width: 6),
                            Text(_sortLabels[_sort]!),
                          ]),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (rows.isEmpty)
                    Text('Nothing matches. Try another filter or word.', style: TextStyle(color: p.muted))
                  else
                    _Group(title: 'Every subscription', rows: rows, max: max),
                  if (soon.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          CardHeader(
                            title: 'Coming up',
                            subtitle: 'Next 30 days',
                            trailing: Text(formatPaiseShort(soon.fold(0, (t, x) => t + x.item.amountPaise)),
                                style: const TextStyle(fontWeight: FontWeight.w700)),
                          ),
                          for (final x in soon)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 6),
                              child: Row(children: [
                                SizedBox(
                                  width: 92,
                                  child: Text(formatDate(x.item.nextDueDate), style: TextStyle(color: p.muted, fontSize: 13)),
                                ),
                                Expanded(child: Text(x.item.description, overflow: TextOverflow.ellipsis)),
                                const SizedBox(width: 8),
                                Text(formatPaiseShort(x.item.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                              ]),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (groups.length > 1) ...[
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const CardHeader(title: 'By category', subtitle: 'What each costs in a year'),
                          for (final g in groups)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                                Row(children: [
                                  Expanded(child: Text('${g.name} · ${g.count}')),
                                  Text(formatPaiseShort(g.yearlyPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                                ]),
                                const SizedBox(height: 4),
                                Meter(height: 4, parts: [
                                  (share: s.yearlyPaise > 0 ? g.yearlyPaise / s.yearlyPaise : 0.0, color: p.want),
                                ]),
                              ]),
                            ),
                        ],
                      ),
                    ),
                  ],
                  if (s.active.length > 1) ...[
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const CardHeader(title: 'If you cut the biggest', bottomGap: 4),
                          Text('Stopping ${s.active.first.item.description} keeps '
                              '${formatPaiseShort(s.active.first.yearlyPaise)} a year, about '
                              '${formatPaiseShort((s.active.first.yearlyPaise / 1200).round() * 100)} a month.'),
                        ],
                      ),
                    ),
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

class _HeroFigure extends StatelessWidget {
  const _HeroFigure({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(color: p.heroMuted, fontSize: 12)),
        Text(value, style: TextStyle(color: p.heroText, fontWeight: FontWeight.w700)),
      ],
    );
  }
}

class _Group extends StatelessWidget {
  const _Group({required this.title, required this.rows, required this.max});

  final String title;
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
          CardHeader(title: title, bottomGap: 0),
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
                          '${s.item.paused ? ' · paused' : ' · next ${formatDate(s.item.nextDueDate)}'}',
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

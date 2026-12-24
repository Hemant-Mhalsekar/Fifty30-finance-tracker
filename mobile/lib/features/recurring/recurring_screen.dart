import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/recurring.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/meter.dart';
import '../../widgets/recurring_suggestions.dart';
import '../../widgets/type_style.dart';

/// Recurring payments: rent, SIPs, a maid on Saturdays. Nothing is logged by itself: when one is
/// due, Home asks to Add or Skip it. Here they are set up, edited, paused and deleted.
class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, List<Category> categories, [RecurringExpense? item]) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _RecurringSheet(categories: categories, item: item),
    );
    if (changed == true) refreshAll(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final recurring = ref.watch(recurringProvider);
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final byId = {for (final c in categories) c.id: c};

    return Scaffold(
      appBar: AppBar(
        title: const Text('Recurring payments'),
        actions: [
          TextButton(onPressed: () => context.push('/subscriptions'), child: const Text('Subscriptions')),
        ],
      ),
      floatingActionButton: categories.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => _open(context, ref, categories),
              icon: const Icon(Icons.add),
              label: const Text('New'),
            ),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(recurringProvider);
            ref.invalidate(recurringSuggestionsProvider);
            await ref.read(recurringProvider.future);
          },
          child: recurring.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => ListView(padding: const EdgeInsets.all(20), children: [ErrorText(e.toString())]),
            data: (items) => ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
              children: [
                if (categories.isNotEmpty) RecurringSuggestions(categories: categories),
                if (items.isEmpty)
                  EmptyState(
                    icon: Icons.event_repeat_outlined,
                    title: 'No recurring payments yet',
                    body: 'Add rent, SIPs, EMIs, subscriptions or a weekly payment. When one is due, Home asks you '
                        'to add it (with the amount you actually paid) or skip it. Nothing is logged without a tap.',
                    action: categories.isEmpty ? null : 'Add a recurring payment',
                    onAction: () => _open(context, ref, categories),
                  ),
                for (final item in items) ...[
                  _RecurringRow(
                    item: item,
                    category: byId[item.categoryId],
                    onTap: categories.isEmpty ? null : () => _open(context, ref, categories, item),
                  ),
                  const SizedBox(height: 8),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RecurringRow extends StatelessWidget {
  const _RecurringRow({required this.item, required this.category, this.onTap});

  final RecurringExpense item;
  final Category? category;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final type = category?.type ?? item.type ?? BudgetType.need;
    final style = typeStyle(context, type);
    final status = item.paused
        ? 'Paused'
        : item.due
            ? 'Due ${formatDate(item.nextDueDate)}'
            : 'Next ${formatDate(item.nextDueDate)}';
    return Material(
      color: p.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.border)),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              TypeBadge(background: style.soft, foreground: style.text, icon: style.icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.description, style: const TextStyle(fontWeight: FontWeight.w600)),
                    Text('${scheduleLabel(item.schedule, brief: true)} · ${category?.name ?? 'Category'}',
                        style: TextStyle(color: p.muted, fontSize: 13)),
                    Text(status,
                        style: TextStyle(
                            color: item.due && !item.paused ? p.wantText : p.muted,
                            fontSize: 13,
                            fontWeight: item.due ? FontWeight.w600 : FontWeight.w400)),
                  ],
                ),
              ),
              Text(formatPaiseShort(item.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
        ),
      ),
    );
  }
}

/// New or edit: category, amount, description, how often and on which day; editing adds Pause and Delete.
class _RecurringSheet extends ConsumerStatefulWidget {
  const _RecurringSheet({required this.categories, this.item});

  final List<Category> categories;
  final RecurringExpense? item;

  @override
  ConsumerState<_RecurringSheet> createState() => _RecurringSheetState();
}

class _RecurringSheetState extends ConsumerState<_RecurringSheet> {
  late final TextEditingController _amount;
  late final TextEditingController _description;
  String? _categoryId;
  BudgetType? _type;
  late Schedule _schedule;
  late bool _paused;
  bool _busy = false;
  bool _confirmDelete = false;
  String? _error;

  bool get _editing => widget.item != null;

  @override
  void initState() {
    super.initState();
    final item = widget.item;
    _amount = TextEditingController(text: item == null ? '' : _plain(item.amountPaise));
    _description = TextEditingController(text: item?.description ?? '');
    _categoryId = item?.categoryId;
    _type = item?.type;
    _schedule = item?.schedule ?? defaultSchedule(Frequency.monthly, todayIst());
    _paused = item?.paused ?? false;
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  static String _plain(int paise) {
    final fraction = paise % 100;
    return fraction == 0 ? '${paise ~/ 100}' : '${paise ~/ 100}.${fraction.toString().padLeft(2, '0')}';
  }

  Category? get _category {
    for (final c in widget.categories) {
      if (c.id == _categoryId) return c;
    }
    return null;
  }

  void _setFrequency(Frequency frequency) {
    if (frequency == _schedule.frequency) return;
    setState(() => _schedule = defaultSchedule(frequency, todayIst()));
  }

  Future<void> _save() async {
    final amount = parseRupeesToPaise(_amount.text);
    final description = _description.text.trim();
    final category = _category;
    String? problem;
    if (amount == null || amount < 1 || amount > 10000000000) {
      problem = 'Enter an amount between ₹0.01 and ₹10,00,00,000, with at most 2 decimals';
    } else if (category == null) {
      problem = 'Choose a category';
    } else if (category.type == null && _type == null) {
      problem = 'Choose whether this is a need, a want or an investment';
    } else if (description.isEmpty || description.length > 200) {
      problem = 'Enter a description of up to 200 characters';
    }
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    final input = RecurringInput(
      categoryId: category!.id,
      amountPaise: amount!,
      description: description,
      schedule: _schedule,
      type: category.type == null ? _type : null,
    );
    await _run(() async {
      final repository = ref.read(repositoryProvider);
      if (_editing) {
        await repository.updateRecurring(widget.item!.id, input, paused: _paused);
      } else {
        await repository.createRecurring(input);
      }
    });
  }

  Future<void> _delete() => _run(() => ref.read(repositoryProvider).deleteRecurring(widget.item!.id));

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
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
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final category = _category;
    final usable = widget.categories.where((c) => !c.archived || c.id == _categoryId).toList();

    Widget dayDropdown(String label, int value, int count, ValueChanged<int> onChanged, {String Function(int)? name}) =>
        DropdownButtonFormField<int>(
          key: ValueKey('$label-$count-${_schedule.frequency}'),
          initialValue: value.clamp(1, count),
          decoration: fieldDecoration(context, label),
          items: [
            for (var i = 1; i <= count; i++) DropdownMenuItem(value: i, child: Text(name == null ? '$i' : name(i))),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        );

    final Widget dayPicker = switch (_schedule.frequency) {
      Frequency.weekly => dayDropdown('Due every week on', _schedule.dayOfWeek ?? 1, 7,
          (v) => setState(() => _schedule = Schedule(frequency: Frequency.weekly, dayOfWeek: v)),
          name: (i) => weekdays[i - 1]),
      Frequency.monthly => dayDropdown('Due every month on day', _schedule.dayOfMonth ?? 1, 31,
          (v) => setState(() => _schedule = Schedule(frequency: Frequency.monthly, dayOfMonth: v))),
      Frequency.yearly => Row(
          children: [
            Expanded(
              child: dayDropdown('Month', _schedule.monthOfYear ?? 1, 12, (v) {
                setState(() => _schedule = Schedule(
                      frequency: Frequency.yearly,
                      monthOfYear: v,
                      dayOfMonth: (_schedule.dayOfMonth ?? 1).clamp(1, daysInMonth(v)),
                    ));
              }, name: (i) => months[i - 1]),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: dayDropdown('Day', _schedule.dayOfMonth ?? 1, daysInMonth(_schedule.monthOfYear ?? 1),
                  (v) => setState(() => _schedule = Schedule(
                        frequency: Frequency.yearly,
                        monthOfYear: _schedule.monthOfYear ?? 1,
                        dayOfMonth: v,
                      ))),
            ),
          ],
        ),
    };

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_editing ? 'Edit recurring payment' : 'New recurring payment',
                style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: _description,
              decoration: fieldDecoration(context, 'Description', hint: 'House rent, SIP, maid'),
              textCapitalization: TextCapitalization.sentences,
              maxLength: 200,
            ),
            TextField(
              controller: _amount,
              decoration: fieldDecoration(context, 'Usual amount', prefixText: '₹ ',
                  helper: 'You can change it each time it comes due.'),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
            ),
            const SizedBox(height: 14),
            Text('Category', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final c in usable)
                  ChoiceChip(
                    label: Text(c.name),
                    selected: c.id == _categoryId,
                    showCheckmark: false,
                    onSelected: (_) => setState(() {
                      _categoryId = c.id;
                      if (c.type != null) _type = null;
                    }),
                  ),
              ],
            ),
            if (category != null && category.type == null) ...[
              const SizedBox(height: 8),
              SegmentedButton<BudgetType>(
                segments: [for (final t in BudgetType.values) ButtonSegment(value: t, label: Text(t.label))],
                selected: {?_type},
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _type = s.isEmpty ? null : s.first),
              ),
            ],
            const SizedBox(height: 16),
            Text('Repeats', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            SegmentedButton<Frequency>(
              segments: [for (final f in Frequency.values) ButtonSegment(value: f, label: Text(f.label))],
              selected: {_schedule.frequency},
              showSelectedIcon: false,
              onSelectionChanged: (s) => _setFrequency(s.first),
            ),
            const SizedBox(height: 14),
            dayPicker,
            const SizedBox(height: 6),
            Text(scheduleLabel(_schedule), style: TextStyle(color: p.muted, fontSize: 13)),
            if (_editing) ...[
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Paused'),
                subtitle: Text('While paused it never comes due. Resuming skips what passed meanwhile.',
                    style: TextStyle(color: p.muted, fontSize: 13)),
                value: _paused,
                onChanged: _busy ? null : (v) => setState(() => _paused = v),
              ),
            ],
            if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : (_editing ? 'Save changes' : 'Add recurring payment')),
            ),
            if (_editing) ...[
              const SizedBox(height: 8),
              if (!_confirmDelete)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _confirmDelete = true),
                  style: TextButton.styleFrom(foregroundColor: p.danger),
                  child: const Text('Delete this recurring payment'),
                )
              else ...[
                Text('Expenses it already added stay.', style: TextStyle(color: p.muted, fontSize: 13)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: p.danger),
                        onPressed: _busy ? null : _delete,
                        child: const Text('Delete'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: _busy ? null : () => setState(() => _confirmDelete = false),
                        child: const Text('Keep it'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}

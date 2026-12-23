import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../core/recurring.dart';
import '../core/theme.dart';
import '../data/api_exception.dart';
import '../data/models.dart';
import '../state/data.dart';
import 'app_card.dart';

/// "Looks like a monthly payment": payments seen in 3+ months at about the same amount and day,
/// offered as recurring payments in one tap. Nothing when there are none.
class RecurringSuggestions extends ConsumerStatefulWidget {
  const RecurringSuggestions({super.key, required this.categories});

  final List<Category> categories;

  @override
  ConsumerState<RecurringSuggestions> createState() => _RecurringSuggestionsState();
}

class _RecurringSuggestionsState extends ConsumerState<RecurringSuggestions> {
  String? _busy;
  String? _error;

  Future<void> _act(RecurringSuggestion s, {required bool accept}) async {
    setState(() {
      _busy = s.description;
      _error = null;
    });
    final repository = ref.read(repositoryProvider);
    try {
      String? note;
      if (accept) {
        final category = widget.categories.where((c) => c.id == s.categoryId).firstOrNull;
        final created = await repository.createRecurring(RecurringInput(
          categoryId: s.categoryId,
          amountPaise: s.amountPaise,
          description: s.description,
          schedule: Schedule(frequency: Frequency.monthly, dayOfMonth: s.dayOfMonth),
          // Only a category without a fixed type (Other) takes one.
          type: category != null && category.type == null ? s.type : null,
        ));
        note = created.due
            ? '${created.description} is now recurring. It is due today.'
            : '${created.description} is now recurring. First due ${formatDate(created.nextDueDate)}.';
        ref.invalidate(recurringProvider);
      } else {
        await repository.dismissRecurringSuggestion(s.description);
      }
      ref.invalidate(recurringSuggestionsProvider);
      if (mounted && note != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = ref.watch(recurringSuggestionsProvider).value ?? const <RecurringSuggestion>[];
    if (items.isEmpty) return const SizedBox.shrink();
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Looks like a monthly payment', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text("Make it recurring and Fifty30 reminds you when it's due, so it's one tap to log.",
                style: TextStyle(color: p.muted)),
            for (final s in items) ...[
              const Divider(height: 24),
              Text('${s.description} · ${formatPaise(s.amountPaise)}',
                  style: const TextStyle(fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                [
                  ?widget.categories.where((c) => c.id == s.categoryId).firstOrNull?.name,
                  'around the ${ordinal(s.dayOfMonth)}, seen in ${s.timesSeen} months',
                ].join(' · '),
                style: TextStyle(color: p.muted),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      onPressed: _busy == null ? () => _act(s, accept: true) : null,
                      child: Text(_busy == s.description ? 'Saving…' : 'Make it recurring'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _busy == null ? () => _act(s, accept: false) : null,
                      child: const Text('Not recurring'),
                    ),
                  ),
                ],
              ),
            ],
            if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
          ],
        ),
      ),
    );
  }
}

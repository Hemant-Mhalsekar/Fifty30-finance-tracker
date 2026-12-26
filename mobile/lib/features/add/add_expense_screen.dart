import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/quick_repeats.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/device_prefs.dart';
import '../../widgets/app_card.dart';
import '../../widgets/expense_form.dart';
import '../../widgets/smart_add_panel.dart';

const _savedOffline = 'Saved on this phone. It will be sent when the server is reachable.';

/// Add expense as a page: what the home screen widget, notifications and links open.
class AddExpenseScreen extends StatelessWidget {
  const AddExpenseScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Add expense')),
        body: const SafeArea(child: AddExpenseBody()),
      );
}

/// Add expense over the screen you're on: the + button. It stays open for the next one; drag it
/// down or press Back to close it. Its own messenger, so "Saved" shows on the sheet, not behind it.
Future<void> showAddExpenseSheet(BuildContext context) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.9,
          minChildSize: 0.5,
          maxChildSize: 0.95,
          builder: (context, controller) => ScaffoldMessenger(
            child: Scaffold(
              backgroundColor: Colors.transparent,
              body: AddExpenseBody(scrollController: controller, inSheet: true),
            ),
          ),
        ),
      ),
    );

/// One-tap "Log again" chips, then the form (or Smart add in its place). Works offline: the
/// expense waits on the phone and is sent later, never twice.
class AddExpenseBody extends ConsumerStatefulWidget {
  const AddExpenseBody({super.key, this.scrollController, this.inSheet = false});

  final ScrollController? scrollController;

  /// In the sheet the title sits in the list, since there is no app bar.
  final bool inSheet;

  @override
  ConsumerState<AddExpenseBody> createState() => _AddExpenseBodyState();
}

class _AddExpenseBodyState extends ConsumerState<AddExpenseBody> {
  String? _repeatStatus;
  String? _repeatError;
  bool _repeating = false;

  /// Smart add replaces the form in the same card, so it's one tap away and nothing new opens.
  bool _smart = false;

  Future<String> _save(NewExpense expense, Category category) async {
    final sent = await ref.read(pendingProvider.notifier).add(expense, category);
    if (mounted) savedFeedback(context, ref);
    return sent ? 'Saved ${formatPaise(expense.amountPaise)} in ${category.name}.' : _savedOffline;
  }

  Future<void> _logAgain(QuickRepeat repeat) async {
    if (_repeating) return;
    setState(() {
      _repeating = true;
      _repeatStatus = null;
      _repeatError = null;
    });
    try {
      final status = await _save(repeat.expenseOn(todayIst()), repeat.category);
      if (mounted) setState(() => _repeatStatus = status);
    } on ApiException catch (e) {
      if (mounted) setState(() => _repeatError = e.message);
    } finally {
      if (mounted) setState(() => _repeating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final categories = ref.watch(categoriesProvider);
    // Recent use only orders the chips; without it they are alphabetical.
    final recent = ref.watch(recentExpensesProvider).value ?? const <Expense>[];

    return categories.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => Padding(
            padding: const EdgeInsets.all(20),
            child: AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ErrorText(e is ApiException && e.isNetwork
                      ? 'You are offline, and your categories are not saved on this phone yet. Open Add expense once while online.'
                      : e.toString()),
                  const SizedBox(height: 12),
                  OutlinedButton(onPressed: () => ref.invalidate(categoriesProvider), child: const Text('Try again')),
                ],
              ),
            ),
          ),
          data: (all) {
            final repeats = quickRepeats(recent, all);
            return ListView(
              controller: widget.scrollController,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                if (widget.inSheet) ...[
                  Semantics(
                    header: true,
                    child: Text('Add expense',
                        style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  ),
                  const SizedBox(height: 12),
                ],
                if (repeats.isNotEmpty) ...[
                  Text('Log again', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in repeats)
                        ActionChip(
                          label: Text('${r.description} · ${formatPaiseShort(r.amountPaise)}'),
                          onPressed: _repeating ? null : () => _logAgain(r),
                        ),
                    ],
                  ),
                  if (_repeatStatus != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(_repeatStatus!, style: TextStyle(color: p.success, fontWeight: FontWeight.w600)),
                    ),
                  if (_repeatError != null) Padding(padding: const EdgeInsets.only(top: 8), child: ErrorText(_repeatError!)),
                  const SizedBox(height: 20),
                ],
                AppCard(
                  child: AnimatedSize(
                    duration: const Duration(milliseconds: 200),
                    alignment: Alignment.topCenter,
                    child: _smart
                        ? SmartAddPanel(
                            onClose: () => setState(() => _smart = false),
                            onFinished: (note) {
                              setState(() => _smart = false);
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
                            },
                          )
                        : ExpenseForm(
                            categories: orderByRecentUse(all, recent),
                            submitLabel: 'Save expense',
                            resetAfterSubmit: true,
                            accounts: ref.watch(netWorthProvider).value?.accounts ?? const [],
                            onSubmit: _save,
                            // Paste a bank/UPI message, or type or say a quick line.
                            sideAction: OutlinedButton.icon(
                              onPressed: () => setState(() => _smart = true),
                              icon: const Icon(Icons.auto_awesome, size: 18),
                              label: const Text('Smart add'),
                            ),
                          ),
                  ),
                ),
              ],
            );
          },
        );
  }
}

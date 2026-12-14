import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/expense_form.dart';
import '../../widgets/expense_row.dart';

/// Every expense, newest first, 20 at a time, grouped by day. Tap one to edit or delete it.
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key});

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  final List<Expense> _items = [];
  int _nextPage = 0;
  int _totalItems = 0;
  bool _hasMore = true;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref.read(repositoryProvider).expenses(page: reset ? 0 : _nextPage);
      if (!mounted) return;
      setState(() {
        if (reset) _items.clear();
        _items.addAll(page.items);
        _nextPage = page.page + 1;
        _totalItems = page.totalItems;
        _hasMore = _nextPage < page.totalPages;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit(Expense expense, List<Category> categories) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _EditSheet(expense: expense, categories: categories),
    );
    if (changed == true) {
      refreshAll(ref);
      await _load(reset: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final categories = ref.watch(categoriesProvider).value ?? const <Category>[];
    final names = {for (final c in categories) c.id: c.name};

    final children = <Widget>[
      Text('Expenses', style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: Text('$_totalItems logged', style: TextStyle(color: p.muted)),
      ),
    ];
    String? day;
    for (final e in _items) {
      if (e.expenseDate != day) {
        day = e.expenseDate;
        children.add(Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Text(formatDate(day), style: TextStyle(color: p.muted, fontWeight: FontWeight.w700)),
        ));
      }
      children.add(ExpenseRow(
        expense: e,
        categoryName: names[e.categoryId] ?? 'Category',
        showDate: false,
        onTap: categories.isEmpty ? null : () => _edit(e, categories),
      ));
    }
    if (_error != null) children.add(Padding(padding: const EdgeInsets.only(top: 12), child: ErrorText(_error!)));
    if (_loading) {
      children.add(const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())));
    } else if (_hasMore && _items.isNotEmpty) {
      children.add(Padding(
        padding: const EdgeInsets.only(top: 12),
        child: OutlinedButton(onPressed: _load, child: const Text('Show more')),
      ));
    } else if (_items.isEmpty && _error == null) {
      children.add(Text('Nothing logged yet. Tap Add expense to start.', style: TextStyle(color: p.muted)));
    }

    return SafeArea(
      child: RefreshIndicator(
        onRefresh: () => _load(reset: true),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 96),
          children: children,
        ),
      ),
    );
  }
}

class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.expense, required this.categories});

  final Expense expense;
  final List<Category> categories;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
  bool _confirmDelete = false;
  bool _deleting = false;
  String? _error;

  Future<void> _delete() async {
    setState(() {
      _deleting = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).deleteExpense(widget.expense.id);
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _deleting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    // An archived category stays selectable for the expense that already uses it.
    final usable = widget.categories.where((c) => !c.archived || c.id == widget.expense.categoryId).toList();
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Edit expense', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            ExpenseForm(
              initial: widget.expense,
              categories: usable,
              submitLabel: 'Save changes',
              onSubmit: (expense, category) async {
                await ref.read(repositoryProvider).updateExpense(widget.expense.id, expense);
                if (context.mounted) Navigator.of(context).pop(true);
                return null;
              },
            ),
            const SizedBox(height: 12),
            if (!_confirmDelete)
              TextButton(
                onPressed: () => setState(() => _confirmDelete = true),
                style: TextButton.styleFrom(foregroundColor: p.danger),
                child: const Text('Delete this expense'),
              )
            else
              Row(
                children: [
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: p.danger),
                      onPressed: _deleting ? null : _delete,
                      child: Text(_deleting ? 'Deleting…' : 'Delete'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _deleting ? null : () => setState(() => _confirmDelete = false),
                      child: const Text('Keep it'),
                    ),
                  ),
                ],
              ),
            if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
          ],
        ),
      ),
    );
  }
}

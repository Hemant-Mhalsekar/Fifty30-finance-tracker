import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/dates.dart';
import '../../core/export.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/device_prefs.dart';
import '../../widgets/app_card.dart';
import '../../widgets/empty_state.dart';
import '../../widgets/ask_sheet.dart';
import '../../widgets/expense_form.dart';
import '../../widgets/expense_row.dart';
import '../add/add_expense_screen.dart';
import '../friends/split_sheet.dart';

/// Expenses, newest first, 20 at a time, grouped by day with each day's total. Search by
/// description, filter by type, dates and category; it opens on this pay cycle, like the website.
/// Tap one to edit or delete it.
class ExpensesScreen extends ConsumerStatefulWidget {
  const ExpensesScreen({super.key, this.initialFilter});

  /// From a link (a category in a report); without one, this pay cycle.
  final ExpenseFilter? initialFilter;

  @override
  ConsumerState<ExpensesScreen> createState() => _ExpensesScreenState();
}

class _ExpensesScreenState extends ConsumerState<ExpensesScreen> {
  final List<Expense> _items = [];
  final Map<String, int> _dayTotals = {};
  final _search = TextEditingController();
  Timer? _debounce;
  ExpenseFilter _filter = const ExpenseFilter();
  ({String from, String to})? _cycle;
  int _nextPage = 0;
  int _totalItems = 0;
  int _totalPaise = 0;
  bool _hasMore = true;
  bool _loading = false;
  bool _exporting = false;
  // Bumped on every new search, so a slow answer for an older filter is dropped.
  int _generation = 0;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialFilter != null) {
      _filter = widget.initialFilter!;
      _search.text = _filter.query;
    }
    _start();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  // Opens on this pay cycle; without it (offline, say), on everything.
  Future<void> _start() async {
    try {
      final cycle = await ref.read(currentCycleProvider.future);
      _cycle = (from: cycle.periodStart, to: cycle.periodEnd);
      if (widget.initialFilter == null) {
        _filter = _filter.copyWith(from: () => cycle.periodStart, to: () => cycle.periodEnd);
      }
    } on Object {
      // Keep "all time".
    }
    await _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    final generation = reset ? ++_generation : _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await ref.read(repositoryProvider).expenses(page: reset ? 0 : _nextPage, filter: _filter);
      if (!mounted || generation != _generation) return;
      setState(() {
        if (reset) {
          _items.clear();
          _dayTotals.clear();
        }
        _items.addAll(page.items);
        _dayTotals.addAll(page.dayTotals);
        _nextPage = page.page + 1;
        _totalItems = page.totalItems;
        _totalPaise = page.totalPaise;
        _hasMore = _nextPage < page.totalPages;
      });
    } on ApiException catch (e) {
      if (mounted && generation == _generation) setState(() => _error = e.message);
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  // The list's matches as a CSV file, handed to Android's share menu (Drive, Gmail, Files...).
  Future<void> _export() async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final bytes = await ref.read(repositoryProvider).exportExpenses(_filter);
      await SharePlus.instance.share(ShareParams(
        files: [XFile.fromData(bytes, mimeType: 'text/csv')],
        fileNameOverrides: [csvFileName(_filter, todayIst())],
        subject: 'Fifty30 expenses',
      ));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } on Object {
      messenger.showSnackBar(const SnackBar(content: Text("Couldn't open the share menu. Try again.")));
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  void _apply(ExpenseFilter filter) {
    setState(() => _filter = filter);
    _load(reset: true);
  }

  void _onSearch(String text) {
    _debounce?.cancel();
    if (text.trim().length > 100) {
      setState(() => _error = 'Search must be at most 100 characters');
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () => _apply(_filter.copyWith(query: text)));
  }

  Future<void> _edit(Expense expense, List<Category> categories) async {
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _EditSheet(expense: expense, categories: categories),
    );
    if (result == _EditSheet.deleted) {
      _deleteWithUndo(expense);
    } else if (result == _EditSheet.split) {
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      final note = await showSplitSheet(context, expense);
      if (note == null) return;
      messenger.showSnackBar(SnackBar(content: Text(note)));
      await _load(reset: true);
    } else if (result == true) {
      refreshAll(ref);
      await _load(reset: true);
    }
  }

  // Deleted but still undoable: gone from the list at once, deleted for real when "Undo" has been
  // on screen for 5 seconds without a tap (or when another one is deleted).
  Expense? _pending;
  int _pendingIndex = 0;

  void _deleteWithUndo(Expense expense) {
    final messenger = ScaffoldMessenger.of(context);
    // Only one waits at a time: a second delete lets the first one go through now.
    messenger.hideCurrentSnackBar();
    final index = _items.indexWhere((e) => e.id == expense.id);
    if (index < 0) return;
    setState(() {
      _items.removeAt(index);
      _totalItems -= 1;
    });
    _pending = expense;
    _pendingIndex = index;
    final repo = ref.read(repositoryProvider);
    final description = expense.description.length > 30 ? '${expense.description.substring(0, 30)}…' : expense.description;
    final bar = messenger.showSnackBar(SnackBar(
      content: Text('Deleted "$description"'),
      duration: const Duration(seconds: 5),
      persist: false,
      action: SnackBarAction(label: 'Undo', onPressed: () {}),
    ));
    bar.closed.then((reason) async {
      if (_pending?.id != expense.id) return;
      _pending = null;
      if (reason == SnackBarClosedReason.action) {
        if (mounted) {
          setState(() {
            _items.insert(_pendingIndex.clamp(0, _items.length), expense);
            _totalItems += 1;
          });
        }
        return;
      }
      try {
        await repo.deleteExpense(expense.id);
        if (mounted) refreshAll(ref);
      } on ApiException catch (e) {
        messenger.showSnackBar(SnackBar(content: Text(e.message)));
        if (mounted) await _load(reset: true);
      }
    });
  }

  // Ask Fifty30; "Show these expenses" puts its filter on this list.
  Future<void> _openAsk() async {
    final filter = await showModalBottomSheet<ExpenseFilter>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => const AskSheet(),
    );
    if (filter == null || !mounted) return;
    _debounce?.cancel();
    _search.text = filter.query;
    _apply(filter);
  }

  Future<void> _openFilters(List<Category> categories) async {
    final picked = await showModalBottomSheet<ExpenseFilter>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _FilterSheet(filter: _filter, cycle: _cycle, categories: categories),
    );
    if (picked != null) _apply(picked);
  }

  String _rangeLabel() {
    final f = _filter;
    if (f.from == null && f.to == null) return 'All time';
    if (_cycle != null && f.from == _cycle!.from && f.to == _cycle!.to) return 'This cycle';
    return '${f.from == null ? 'Start' : formatDate(f.from!)} – ${f.to == null ? 'today' : formatDate(f.to!)}';
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    // Archived ones too, so old expenses still show their category's name.
    final categories = ref.watch(allCategoriesProvider).value ?? const <Category>[];
    final names = {for (final c in categories) c.id: c.name};
    final emojis = {for (final c in categories) c.id: c.emoji};
    final categoryName = _filter.categoryId == null ? null : names[_filter.categoryId];
    final swipe = ref.watch(devicePrefsProvider.select((p) => p.swipeActions));

    final children = <Widget>[
      Row(
        children: [
          Expanded(child: Text('Expenses', style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800))),
          TextButton.icon(
            onPressed: _openAsk,
            icon: const Icon(Icons.auto_awesome, size: 18),
            label: const Text('Ask'),
          ),
          IconButton(
            tooltip: 'Import a statement (CSV)',
            onPressed: () => context.push('/import'),
            icon: const Icon(Icons.upload_file),
          ),
          IconButton(
            tooltip: 'Export as CSV',
            onPressed: _exporting || _totalItems == 0 ? null : _export,
            icon: _exporting
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.ios_share),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(top: 4, bottom: 12),
        child: Text(
          '${formatPaiseShort(_totalPaise)} across $_totalItems ${_totalItems == 1 ? 'expense' : 'expenses'}',
          style: TextStyle(color: p.muted),
        ),
      ),
      TextField(
        controller: _search,
        decoration: fieldDecoration(context, 'Search descriptions').copyWith(
          prefixIcon: const Icon(Icons.search),
          suffixIcon: _search.text.isEmpty
              ? null
              : IconButton(
                  tooltip: 'Clear search',
                  icon: const Icon(Icons.close),
                  onPressed: () {
                    _search.clear();
                    _onSearch('');
                    setState(() {});
                  },
                ),
        ),
        textInputAction: TextInputAction.search,
        onChanged: (v) {
          setState(() {});
          _onSearch(v);
        },
      ),
      const SizedBox(height: 10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            ActionChip(
              avatar: const Icon(Icons.tune, size: 18),
              label: Text(categoryName == null ? _rangeLabel() : '${_rangeLabel()} · $categoryName'),
              onPressed: () => _openFilters(categories),
            ),
            const SizedBox(width: 8),
            for (final option in <BudgetType?>[null, ...BudgetType.values]) ...[
              ChoiceChip(
                label: Text(option?.label ?? 'All'),
                selected: _filter.type == option,
                showCheckmark: false,
                onSelected: (_) => _apply(_filter.copyWith(type: () => option)),
              ),
              const SizedBox(width: 6),
            ],
          ],
        ),
      ),
      const SizedBox(height: 4),
    ];
    String? day;
    for (final e in _items) {
      if (e.expenseDate != day) {
        day = e.expenseDate;
        final total = _dayTotals[day];
        children.add(Padding(
          padding: const EdgeInsets.only(top: 14, bottom: 2),
          child: Row(
            children: [
              Expanded(child: Text(formatDate(day), style: TextStyle(color: p.muted, fontWeight: FontWeight.w700))),
              if (total != null) Text(formatPaiseShort(total), style: TextStyle(color: p.muted, fontWeight: FontWeight.w700)),
            ],
          ),
        ));
      }
      final row = ExpenseRow(
        expense: e,
        categoryName: names[e.categoryId] ?? 'Category',
        categoryEmoji: emojis[e.categoryId],
        showDate: false,
        onTap: categories.isEmpty ? null : () => _edit(e, categories),
      );
      children.add(!swipe || categories.isEmpty
          ? row
          : Dismissible(
              key: ValueKey('swipe-${e.id}'),
              background: _SwipeBackground(color: p.need, icon: Icons.edit_outlined, label: 'Edit', start: true),
              secondaryBackground:
                  _SwipeBackground(color: p.danger, icon: Icons.delete_outline, label: 'Delete', start: false),
              confirmDismiss: (direction) async {
                if (direction == DismissDirection.startToEnd) {
                  // Right: edit; the row stays where it is.
                  await _edit(e, categories);
                  return false;
                }
                return true;
              },
              onDismissed: (_) => _deleteWithUndo(e),
              child: row,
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
      final filtered = _filter.query.isNotEmpty || _filter.type != null || _filter.categoryId != null;
      children.add(Padding(
        padding: const EdgeInsets.only(top: 16),
        child: filtered
            ? EmptyState(
                icon: Icons.search,
                title: 'Nothing matches these filters',
                body: 'Try another category or word, or clear the filters to see everything in these dates.',
                action: 'Clear filters',
                onAction: () {
                  _search.clear();
                  _apply(_filter.copyWith(categoryId: () => null, type: () => null, query: ''));
                },
              )
            : EmptyState(
                icon: Icons.receipt_long_outlined,
                title: 'No expenses here yet',
                body: 'Log what you spend and Fifty30 shows where it goes and what you can still spend.',
                action: 'Add expense',
                onAction: () => showAddExpenseSheet(context),
              ),
      ));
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

/// Dates and category. Returns the new filter, or null when closed without applying.
class _FilterSheet extends StatefulWidget {
  const _FilterSheet({required this.filter, required this.cycle, required this.categories});

  final ExpenseFilter filter;
  final ({String from, String to})? cycle;
  final List<Category> categories;

  @override
  State<_FilterSheet> createState() => _FilterSheetState();
}

class _FilterSheetState extends State<_FilterSheet> {
  late ExpenseFilter _filter = widget.filter;

  Future<void> _pickRange() async {
    final today = parseIsoDate(todayIst());
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime.utc(2000),
      lastDate: today,
      initialDateRange: _filter.from != null && _filter.to != null
          ? DateTimeRange(start: parseIsoDate(_filter.from!), end: parseIsoDate(_filter.to!))
          : null,
    );
    if (picked == null) return;
    String iso(DateTime d) => isoDate(DateTime.utc(d.year, d.month, d.day));
    setState(() => _filter = _filter.copyWith(from: () => iso(picked.start), to: () => iso(picked.end)));
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final cycle = widget.cycle;
    final f = _filter;
    final isCycle = cycle != null && f.from == cycle.from && f.to == cycle.to;
    final isAll = f.from == null && f.to == null;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Filters', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            Text('Dates', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (cycle != null)
                  ChoiceChip(
                    label: const Text('This cycle'),
                    selected: isCycle,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _filter = f.copyWith(from: () => cycle.from, to: () => cycle.to)),
                  ),
                ChoiceChip(
                  label: const Text('All time'),
                  selected: isAll,
                  showCheckmark: false,
                  onSelected: (_) => setState(() => _filter = f.copyWith(from: () => null, to: () => null)),
                ),
                ChoiceChip(
                  label: Text(!isCycle && !isAll
                      ? '${f.from == null ? 'Start' : formatDate(f.from!)} – ${f.to == null ? 'today' : formatDate(f.to!)}'
                      : 'Choose dates…'),
                  selected: !isCycle && !isAll,
                  showCheckmark: false,
                  onSelected: (_) => _pickRange(),
                ),
              ],
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String?>(
              initialValue: f.categoryId,
              decoration: fieldDecoration(context, 'Category'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('All categories')),
                for (final c in widget.categories)
                  DropdownMenuItem<String?>(value: c.id, child: Text(c.archived ? '${c.name} (archived)' : c.name)),
              ],
              onChanged: (id) => setState(() => _filter = f.copyWith(categoryId: () => id)),
            ),
            const SizedBox(height: 6),
            Text('Search and the type chips stay as they are.', style: TextStyle(color: p.muted, fontSize: 13)),
            const SizedBox(height: 16),
            FilledButton(onPressed: () => Navigator.of(context).pop(_filter), child: const Text('Show expenses')),
            const SizedBox(height: 8),
            OutlinedButton(
              onPressed: () => Navigator.of(context).pop(ExpenseFilter(
                from: cycle?.from,
                to: cycle?.to,
                type: widget.filter.type,
                query: widget.filter.query,
              )),
              child: const Text('Reset to this cycle'),
            ),
          ],
        ),
      ),
    );
  }
}

/// The swipe's colour, icon and word behind a row.
class _SwipeBackground extends StatelessWidget {
  const _SwipeBackground({required this.color, required this.icon, required this.label, required this.start});

  final Color color;
  final IconData icon;
  final String label;
  final bool start;

  @override
  Widget build(BuildContext context) {
    return Container(
      alignment: start ? Alignment.centerLeft : Alignment.centerRight,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(16)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, color: Colors.white),
          const SizedBox(width: 6),
          Text(label, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _EditSheet extends ConsumerStatefulWidget {
  const _EditSheet({required this.expense, required this.categories});

  /// Popped when "Delete" is tapped: the list deletes it, with Undo.
  static const deleted = 'deleted';

  /// Popped when "Split with friends" is tapped: the list opens the split.
  static const split = 'split';

  final Expense expense;
  final List<Category> categories;

  @override
  ConsumerState<_EditSheet> createState() => _EditSheetState();
}

class _EditSheetState extends ConsumerState<_EditSheet> {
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
              accounts: ref.watch(netWorthProvider).value?.accounts ?? const [],
              submitLabel: 'Save changes',
              onSubmit: (expense, category) async {
                await ref.read(repositoryProvider).updateExpense(widget.expense.id, expense);
                if (context.mounted) Navigator.of(context).pop(true);
                return null;
              },
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).pop(_EditSheet.split),
              icon: const Icon(Icons.group_outlined),
              label: Text(widget.expense.sharedPaise > 0 ? 'Change the split' : 'Split with friends'),
            ),
            // No "are you sure": the list shows Undo for 5 seconds instead.
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop(_EditSheet.deleted),
              style: TextButton.styleFrom(foregroundColor: p.danger),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete this expense'),
            ),
          ],
        ),
      ),
    );
  }
}

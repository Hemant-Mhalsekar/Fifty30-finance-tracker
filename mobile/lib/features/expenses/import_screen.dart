import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/csv_import.dart';
import '../../core/dates.dart';
import '../../core/incoming.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';

class _Row {
  _Row(this.guess)
      : include = !guess.duplicate,
        categoryId = guess.categoryId,
        type = guess.type;

  final ImportGuess guess;
  bool include;
  String? categoryId;
  BudgetType? type;
}

/// Import a bank or UPI statement (CSV): pick the file (or paste it), check which column is which,
/// then check the rows with their guessed categories. Nothing is saved until Import.
class ImportScreen extends ConsumerStatefulWidget {
  const ImportScreen({super.key});

  @override
  ConsumerState<ImportScreen> createState() => _ImportScreenState();
}

class _ImportScreenState extends ConsumerState<ImportScreen> {
  final _paste = TextEditingController();
  List<List<String>>? _cells;
  CsvMapping? _mapping;
  List<_Row>? _rows;
  bool _busy = false;
  String? _error;
  String? _done;

  @override
  void dispose() {
    _paste.dispose();
    super.dispose();
  }

  void _open(String text) {
    final cells = parseCsv(text);
    final width = cells.fold<int>(0, (w, r) => r.length > w ? r.length : w);
    setState(() {
      _error = null;
      _done = null;
      _rows = null;
      if (cells.isEmpty || width < 2) {
        _error = "Couldn't find columns in that file. Is it a CSV export of your statement?";
        _cells = null;
        _mapping = null;
      } else {
        _cells = cells;
        _mapping = guessMapping(cells);
      }
    });
  }

  Future<void> _pick() async {
    try {
      final text = await IncomingIntents.instance.pickCsv();
      if (text != null && mounted) _open(text);
    } on PlatformException catch (e) {
      if (mounted) setState(() => _error = e.message ?? "Couldn't read that file");
    }
  }

  Future<void> _check(ParsedStatement parsed) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final guesses = await ref.read(repositoryProvider).previewImport(parsed.lines.take(maxImportRows).toList());
      if (mounted) setState(() => _rows = [for (final g in guesses) _Row(g)]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save(List<_Row> chosen, Map<String, Category> byId) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(repositoryProvider).importExpenses([
        for (final r in chosen)
          {
            'date': r.guess.date,
            'description': r.guess.description,
            'amountPaise': r.guess.amountPaise,
            'categoryId': r.categoryId,
            if (byId[r.categoryId]?.type == null) 'type': r.type!.apiName,
          },
      ]);
      refreshAll(ref);
      if (!mounted) return;
      setState(() {
        _done = 'Imported ${result.added} ${result.added == 1 ? 'expense' : 'expenses'}'
            '${result.skipped > 0 ? '; ${result.skipped} were already logged.' : '.'}';
        _rows = null;
        _cells = null;
        _mapping = null;
        _paste.clear();
      });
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
    final categories = [for (final c in ref.watch(categoriesProvider).value ?? const <Category>[]) if (!c.archived) c];
    final byId = {for (final c in categories) c.id: c};
    final cells = _cells;
    final mapping = _mapping;
    final parsed = cells != null && mapping != null && mapping.ready ? readLines(cells, mapping) : null;
    final rows = _rows;
    final chosen = [for (final r in rows ?? const <_Row>[]) if (r.include) r];
    final missing = chosen.where((r) => r.categoryId == null || (byId[r.categoryId]?.type == null && r.type == null)).length;
    final total = chosen.fold<int>(0, (t, r) => t + r.guess.amountPaise);
    final width = cells?.fold<int>(0, (w, r) => r.length > w ? r.length : w) ?? 0;
    String columnName(int i) {
      final named = mapping != null && mapping.header && cells!.first.length > i ? cells.first[i] : '';
      return named.isEmpty ? 'Column ${i + 1}' : named;
    }

    Widget columnPick(String label, int value, ValueChanged<int> onChanged, {String? none}) =>
        DropdownButtonFormField<int>(
          initialValue: value,
          isExpanded: true,
          decoration: fieldDecoration(context, label),
          items: [
            if (none != null || value < 0) DropdownMenuItem(value: -1, child: Text(none ?? 'Pick a column')),
            for (var i = 0; i < width; i++)
              DropdownMenuItem(value: i, child: Text(columnName(i), overflow: TextOverflow.ellipsis)),
          ],
          onChanged: (v) {
            if (v != null) onChanged(v);
          },
        );

    return Scaffold(
      appBar: AppBar(title: const Text('Import a statement')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text('A CSV from your bank or UPI app. Only money going out is added.', style: TextStyle(color: p.muted)),
            if (_done != null) ...[
              const SizedBox(height: 12),
              AppCard(color: p.saveSoft, child: Text(_done!)),
            ],
            if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
            const SizedBox(height: 12),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('1. Choose the file', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Text(
                    "Download the statement as CSV from your bank's app or net banking. It's read on this phone; "
                    'only the rows you import are sent.',
                    style: TextStyle(color: p.muted),
                  ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: const Icon(Icons.upload_file),
                    label: Text(cells == null ? 'Choose CSV file' : 'Choose another file'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _paste,
                    minLines: 2,
                    maxLines: 5,
                    decoration: fieldDecoration(context, 'Or paste the CSV text'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () {
                            if (_paste.text.trim().isNotEmpty) _open(_paste.text);
                          },
                    child: const Text('Read pasted text'),
                  ),
                ],
              ),
            ),
            if (cells != null && mapping != null) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('2. Check the columns', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      value: mapping.header,
                      title: const Text('The first row is column names'),
                      onChanged: (v) => setState(() => _mapping = mapping.copyWith(header: v ?? false)),
                    ),
                    columnPick('Date', mapping.date, (v) => setState(() => _mapping = mapping.copyWith(date: v))),
                    const SizedBox(height: 10),
                    columnPick('Description', mapping.description,
                        (v) => setState(() => _mapping = mapping.copyWith(description: v))),
                    const SizedBox(height: 10),
                    columnPick('Amount', mapping.amount, (v) => setState(() => _mapping = mapping.copyWith(amount: v)),
                        none: 'Separate money out / in columns'),
                    const SizedBox(height: 10),
                    if (mapping.amount < 0) ...[
                      columnPick('Money out (debit)', mapping.debit,
                          (v) => setState(() => _mapping = mapping.copyWith(debit: v))),
                      const SizedBox(height: 10),
                      columnPick('Money in (credit), skipped', mapping.credit,
                          (v) => setState(() => _mapping = mapping.copyWith(credit: v)),
                          none: 'None'),
                    ] else
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: mapping.negativeIsOut,
                        title: const Text('Only negative amounts are spending'),
                        subtitle: const Text('Off: every row is spending'),
                        onChanged: (v) => setState(() => _mapping = mapping.copyWith(negativeIsOut: v)),
                      ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: mapping.dayFirst,
                      title: const Text('Dates are day first'),
                      subtitle: Text(mapping.dayFirst ? '03/04/2026 is 3 April' : '03/04/2026 is 4 March'),
                      onChanged: (v) => setState(() => _mapping = mapping.copyWith(dayFirst: v)),
                    ),
                    if (parsed != null)
                      Text(
                        '${parsed.lines.length} ${parsed.lines.length == 1 ? 'payment' : 'payments'} found'
                        '${parsed.skippedIn > 0 ? ', ${parsed.skippedIn} money in skipped' : ''}'
                        '${parsed.unreadable > 0 ? ', ${parsed.unreadable} without a date or amount' : ''}'
                        '${parsed.lines.length > maxImportRows ? '. The first $maxImportRows are checked' : ''}.',
                        style: TextStyle(color: p.muted),
                      ),
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: _busy || parsed == null || parsed.lines.isEmpty ? null : () => _check(parsed),
                      child: Text(_busy && rows == null ? 'Checking…' : 'Check the rows'),
                    ),
                  ],
                ),
              ),
            ],
            if (rows != null) ...[
              const SizedBox(height: 12),
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('3. Check categories', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    Text('${chosen.length} of ${rows.length} ticked · ${formatPaiseShort(total)}',
                        style: TextStyle(color: p.muted)),
                    const SizedBox(height: 4),
                    Text('Rows already in Fifty30 start unticked.', style: TextStyle(color: p.muted, fontSize: 13)),
                    for (final r in rows) ...[
                      const Divider(height: 20),
                      Opacity(
                        opacity: r.include ? 1 : 0.55,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Checkbox(
                                  value: r.include,
                                  onChanged: (v) => setState(() => r.include = v ?? false),
                                ),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(r.guess.description, maxLines: 2, overflow: TextOverflow.ellipsis),
                                      Text(
                                        '${formatDate(r.guess.date)}${r.guess.duplicate ? ' · already logged' : ''}',
                                        style: TextStyle(color: p.muted, fontSize: 13),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(formatPaise(r.guess.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                              ],
                            ),
                            DropdownButtonFormField<String>(
                              initialValue: byId.containsKey(r.categoryId) ? r.categoryId : null,
                              isExpanded: true,
                              decoration: fieldDecoration(context, 'Category'),
                              items: [
                                for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name)),
                              ],
                              onChanged: (v) => setState(() {
                                r.categoryId = v;
                                r.include = true;
                              }),
                            ),
                            if (r.categoryId != null && byId[r.categoryId]?.type == null) ...[
                              const SizedBox(height: 8),
                              DropdownButtonFormField<BudgetType>(
                                initialValue: r.type,
                                decoration: fieldDecoration(context, 'Need or want?'),
                                items: [
                                  for (final t in BudgetType.values)
                                    DropdownMenuItem(value: t, child: Text(t.label)),
                                ],
                                onChanged: (v) => setState(() => r.type = v),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    if (missing > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text('$missing ticked ${missing == 1 ? 'row needs' : 'rows need'} a category first.',
                            style: TextStyle(color: p.wantText)),
                      ),
                    FilledButton(
                      onPressed: _busy || chosen.isEmpty || missing > 0 ? null : () => _save(chosen, byId),
                      child: Text(_busy
                          ? 'Importing…'
                          : 'Import ${chosen.length} ${chosen.length == 1 ? 'expense' : 'expenses'}'),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

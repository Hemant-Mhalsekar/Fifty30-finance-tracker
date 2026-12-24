import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/emoji_picker.dart';
import '../../widgets/meter.dart';
import '../../widgets/type_style.dart';

/// Categories by type: add, rename, retype, archive or restore, delete. "Other" (no type: the type
/// is picked per expense) cannot be changed.
class CategoriesScreen extends ConsumerWidget {
  const CategoriesScreen({super.key});

  Future<void> _open(BuildContext context, WidgetRef ref, [Category? category]) async {
    final changed = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _CategorySheet(category: category),
    );
    if (changed == true) refreshCategories(ref);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final all = ref.watch(allCategoriesProvider);
    final text = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Categories')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _open(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('New'),
      ),
      body: SafeArea(
        child: all.when(
          loading: () => const Center(child: CircularProgressIndicator()),
          error: (e, _) => ListView(padding: const EdgeInsets.all(20), children: [ErrorText(e.toString())]),
          data: (categories) {
            final active = categories.where((c) => !c.archived).toList();
            final archived = categories.where((c) => c.archived).toList();
            Widget group(String title, List<Category> items) => Padding(
                  padding: const EdgeInsets.only(bottom: 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700, color: p.muted)),
                      const SizedBox(height: 6),
                      AppCard(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                        child: Column(
                          children: [
                            for (final c in items)
                              _CategoryRow(category: c, onTap: () => _open(context, ref, c)),
                          ],
                        ),
                      ),
                    ],
                  ),
                );
            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
              children: [
                for (final type in BudgetType.values)
                  if (active.any((c) => c.type == type)) group(type.label, [for (final c in active) if (c.type == type) c]),
                if (active.any((c) => c.type == null))
                  group('Pick the type per expense', [for (final c in active) if (c.type == null) c]),
                if (archived.isNotEmpty) group('Archived', archived),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _CategoryRow extends StatelessWidget {
  const _CategoryRow({required this.category, this.onTap});

  final Category category;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final style = category.type == null ? null : typeStyle(context, category.type!);
    return ListTile(
      contentPadding: EdgeInsets.zero,
      onTap: onTap,
      leading: category.emoji != null
          ? EmojiBadge(emoji: category.emoji!, background: style?.soft ?? p.surface2)
          : style == null
              ? TypeBadge(background: p.surface2, foreground: p.muted, icon: Icons.category_outlined)
              : TypeBadge(background: style.soft, foreground: style.text, icon: style.icon),
      title: Text(category.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: category.type == null
          ? Text(
              category.limitPaise == null
                  ? 'Built in: you can give it an emoji and a limit'
                  : 'Built in · limit ${formatPaiseShort(category.limitPaise!)}',
              style: TextStyle(color: p.muted, fontSize: 13))
          : category.archived
              ? Text('Archived: not offered for new expenses', style: TextStyle(color: p.muted, fontSize: 13))
              : category.limitPaise != null
                  ? Text('Limit ${formatPaiseShort(category.limitPaise!)} a cycle',
                      style: TextStyle(color: p.muted, fontSize: 13))
                  : null,
      trailing: onTap == null ? null : const Icon(Icons.chevron_right),
    );
  }
}

class _CategorySheet extends ConsumerStatefulWidget {
  const _CategorySheet({this.category});

  final Category? category;

  @override
  ConsumerState<_CategorySheet> createState() => _CategorySheetState();
}

class _CategorySheetState extends ConsumerState<_CategorySheet> {
  late final TextEditingController _name;
  BudgetType? _type;
  String? _emoji;
  late final TextEditingController _limit;
  bool _busy = false;
  bool _confirmDelete = false;
  String? _error;
  String? _hint;

  bool get _editing => widget.category != null;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.category?.name ?? '');
    _type = widget.category?.type;
    _emoji = widget.category?.emoji;
    final limit = widget.category?.limitPaise;
    _limit = TextEditingController(text: limit == null ? '' : '${limit ~/ 100}');
  }

  /// "Other" can only get an emoji.
  bool get _builtIn => widget.category != null && widget.category!.type == null;

  @override
  void dispose() {
    _name.dispose();
    _limit.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _hint = null;
    });
    try {
      await action();
      if (mounted) Navigator.of(context).pop(true);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        // Expenses or a recurring payment use it: archiving keeps them and hides the category.
        if (e.status == 409 && _confirmDelete) _hint = 'Archive it instead: its expenses stay and it is no longer offered.';
        _busy = false;
      });
    }
  }

  /// What the limit box says: 0 for empty (no limit), null when it isn't an amount of at least ₹1.
  int? get _typedLimit {
    if (_limit.text.trim().isEmpty) return 0;
    final paise = parseRupeesToPaise(_limit.text);
    return paise != null && paise >= 100 ? paise : null;
  }

  Future<void> _save() async {
    final repository = ref.read(repositoryProvider);
    final current = widget.category;
    final limit = _typedLimit;
    if (limit == null) {
      setState(() => _error = 'Enter a limit of at least ₹1, or leave it empty');
      return;
    }
    final limitChanged = limit != (current?.limitPaise ?? 0);
    if (_builtIn) {
      await _run(() => repository.updateCategory(current!.id,
          emoji: _emoji == current.emoji ? null : (_emoji ?? ''), limitPaise: limitChanged ? limit : null));
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty || name.length > 50) {
      setState(() => _error = 'Enter a name of up to 50 characters');
      return;
    }
    if (_type == null) {
      setState(() => _error = 'Choose a type');
      return;
    }
    await _run(() async {
      if (current == null) {
        await repository.createCategory(name, _type!, emoji: _emoji, limitPaise: limit == 0 ? null : limit);
      } else {
        await repository.updateCategory(
          current.id,
          name: name == current.name ? null : name,
          type: _type == current.type ? null : _type,
          emoji: _emoji == current.emoji ? null : (_emoji ?? ''),
          limitPaise: limitChanged ? limit : null,
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final current = widget.category;
    final unchanged = current != null &&
        _name.text.trim() == current.name &&
        _type == current.type &&
        _emoji == current.emoji &&
        _typedLimit == (current.limitPaise ?? 0);
    final repository = ref.read(repositoryProvider);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(_builtIn ? 'Emoji for ${current!.name}' : (_editing ? 'Edit category' : 'New category'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            if (!_builtIn) ...[
              TextField(
                controller: _name,
                decoration: fieldDecoration(context, 'Name'),
                textCapitalization: TextCapitalization.words,
                maxLength: 50,
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 4),
              SegmentedButton<BudgetType>(
                segments: [for (final t in BudgetType.values) ButtonSegment(value: t, label: Text(t.label))],
                selected: {?_type},
                emptySelectionAllowed: true,
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() => _type = s.isEmpty ? null : s.first),
              ),
              if (_editing && _type != current!.type) ...[
                const SizedBox(height: 6),
                Text('Expenses already logged keep the type they had.', style: TextStyle(color: p.muted, fontSize: 13)),
              ],
              const SizedBox(height: 16),
            ],
            Text('Emoji (optional)', style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            EmojiPicker(value: _emoji, onChanged: (e) => setState(() => _emoji = e)),
            const SizedBox(height: 12),
            TextField(
              controller: _limit,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: fieldDecoration(context, 'Limit per pay cycle (optional)',
                  prefixText: '₹ ', hint: 'No limit', helper: "You're told at 80% and when it's used up."),
              onChanged: (_) => setState(() {}),
            ),
            if (_error != null) ...[const SizedBox(height: 10), ErrorText(_error!)],
            if (_hint != null) ...[const SizedBox(height: 4), Text(_hint!, style: TextStyle(color: p.muted))],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy || unchanged ? null : _save,
              child: Text(_busy ? 'Saving…' : (_editing ? 'Save changes' : 'Add category')),
            ),
            if (current != null && !_builtIn) ...[
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: _busy
                    ? null
                    : () => _run(() => repository.updateCategory(current.id, archived: !current.archived)),
                child: Text(current.archived ? 'Restore' : 'Archive'),
              ),
              const SizedBox(height: 4),
              if (!_confirmDelete)
                TextButton(
                  onPressed: _busy ? null : () => setState(() => _confirmDelete = true),
                  style: TextButton.styleFrom(foregroundColor: p.danger),
                  child: const Text('Delete this category'),
                )
              else
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        style: FilledButton.styleFrom(backgroundColor: p.danger),
                        onPressed: _busy ? null : () => _run(() => repository.deleteCategory(current.id)),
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
        ),
      ),
    );
  }
}

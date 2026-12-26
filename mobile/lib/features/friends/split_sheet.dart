import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';

/// Split an expense with friends. Returns what saving said, or null when closed.
Future<String?> showSplitSheet(BuildContext context, Expense expense) => showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _SplitSheet(expense: expense),
    );

class _SplitSheet extends ConsumerStatefulWidget {
  const _SplitSheet({required this.expense});

  final Expense expense;

  @override
  ConsumerState<_SplitSheet> createState() => _SplitSheetState();
}

class _SplitSheetState extends ConsumerState<_SplitSheet> {
  ExpenseSplit? _split;
  List<Friend> _friends = const [];

  /// Ticked friends and the amount typed for each (rupees).
  final Map<String, TextEditingController> _amounts = {};
  final _name = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    try {
      final split = await repo.split(widget.expense.id);
      final friends = await repo.friends();
      if (!mounted) return;
      setState(() {
        _split = split;
        _friends = friends;
        for (final e in split.shares.entries) {
          _amounts[e.key] = TextEditingController(text: _rupees(e.value));
        }
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  void dispose() {
    for (final c in _amounts.values) {
      c.dispose();
    }
    _name.dispose();
    super.dispose();
  }

  static String _rupees(int paise) {
    final r = paise / 100;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(2);
  }

  /// Equal parts between you and the ticked friends; you keep the leftover paise.
  void _equally(List<String> ids) {
    final total = _split!.totalPaise;
    final each = total ~/ (ids.length + 1);
    setState(() {
      for (final id in _amounts.keys.where((k) => !ids.contains(k)).toList()) {
        _amounts.remove(id)?.dispose();
      }
      for (final id in ids) {
        (_amounts[id] ??= TextEditingController()).text = _rupees(each);
      }
    });
  }

  void _toggle(String id) {
    final ids = _amounts.keys.toList();
    if (!ids.remove(id)) ids.add(id);
    _equally(ids);
  }

  Future<void> _addFriend() async {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    setState(() => _error = null);
    try {
      final friend = await ref.read(repositoryProvider).addFriend(name);
      if (!mounted) return;
      _name.clear();
      setState(() => _friends = [..._friends, friend]);
      _equally([..._amounts.keys, friend.id]);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  Future<void> _save(Map<String, int> shares, int yours, int shared) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(repositoryProvider).setSplit(widget.expense.id, shares);
      refreshAll(ref);
      if (mounted) {
        Navigator.of(context).pop(shares.isEmpty
            ? '${widget.expense.description} is all yours again.'
            : 'Split. Your share is ${formatPaise(yours)}; friends owe you ${formatPaise(shared)}.');
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final split = _split;
    final body = <Widget>[
      Text('Split with friends', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
      const SizedBox(height: 8),
    ];
    if (split == null) {
      body.add(_error != null ? ErrorText(_error!) : const Center(child: CircularProgressIndicator()));
    } else {
      final shares = <String, int>{
        for (final e in _amounts.entries) e.key: parseRupeesToPaise(e.value.text) ?? 0,
      };
      final shared = shares.values.fold<int>(0, (t, v) => t + v);
      final yours = split.totalPaise - shared;
      final bad = shares.values.any((v) => v < 1) || yours < 1;
      body.addAll([
        Row(children: [
          Expanded(child: Text('Whole amount', style: TextStyle(color: p.muted))),
          Text(formatPaise(split.totalPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
        ]),
        if (_friends.isEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text("Add the people who shared it. They don't need Fifty30.", style: TextStyle(color: p.muted)),
          ),
        for (final f in _friends)
          Row(
            children: [
              Expanded(
                child: CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _amounts.containsKey(f.id),
                  title: Text(f.name),
                  onChanged: (_) => _toggle(f.id),
                ),
              ),
              if (_amounts[f.id] case final controller?)
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: controller,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(context, "${f.name}'s share", prefixText: '₹ '),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
            ],
          ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _name,
                maxLength: 50,
                textCapitalization: TextCapitalization.words,
                decoration: fieldDecoration(context, 'Add a friend', hint: 'Asha'),
                onSubmitted: (_) => _addFriend(),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _addFriend, child: const Text('Add')),
          ],
        ),
        if (_amounts.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => _equally(_amounts.keys.toList()),
              child: Text('Split equally with ${_amounts.length} ${_amounts.length == 1 ? 'friend' : 'friends'}'),
            ),
          ),
        Text(
          yours < 1
              ? 'Your share: ₹0. Leave some of it as yours.'
              : 'Your share: ${formatPaise(yours)}${shared > 0 ? ' · they owe you ${formatPaise(shared)}' : ''}',
          style: TextStyle(color: yours < 1 ? p.danger : p.muted),
        ),
        if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _busy || bad ? null : () => _save(shares, yours, shared),
          child: Text(_busy
              ? 'Saving…'
              : shares.isEmpty && split.shares.isNotEmpty
                  ? 'Remove the split'
                  : 'Save split'),
        ),
      ]);
    }
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: body),
      ),
    );
  }
}

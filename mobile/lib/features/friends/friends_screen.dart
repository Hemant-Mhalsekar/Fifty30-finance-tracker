import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../widgets/app_card.dart';
import '../../widgets/empty_state.dart';

/// Friends and what each owes you from split expenses, with Settle up. Friends are just names.
class FriendsScreen extends ConsumerStatefulWidget {
  const FriendsScreen({super.key});

  @override
  ConsumerState<FriendsScreen> createState() => _FriendsScreenState();
}

class _FriendsScreenState extends ConsumerState<FriendsScreen> {
  final _name = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _run(Future<String> Function() action) async {
    setState(() => _error = null);
    final messenger = ScaffoldMessenger.of(context);
    try {
      final message = await action();
      ref.invalidate(friendsProvider);
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final friends = ref.watch(friendsProvider);
    final repo = ref.read(repositoryProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Friends')),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(friendsProvider),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
            children: [
              Text('Split an expense by tapping it on Expenses. Only your share counts in your budget.',
                  style: TextStyle(color: p.muted)),
              if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
              const SizedBox(height: 12),
              ...friends.when<List<Widget>>(
                loading: () => [const Center(child: CircularProgressIndicator())],
                error: (e, _) => [ErrorText(e.toString())],
                data: (list) {
                  final owed = list.fold<int>(0, (t, f) => t + (f.owedPaise > 0 ? f.owedPaise : 0));
                  return [
                    AppCard(
                      child: Row(children: [
                        Expanded(child: Text('Friends owe you', style: TextStyle(color: p.muted))),
                        Text(formatPaise(owed), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                      ]),
                    ),
                    const SizedBox(height: 12),
                    if (list.isEmpty)
                      const EmptyState(
                        icon: Icons.group_outlined,
                        title: 'No friends yet',
                        body: "Add the people you split bills with. They don't need Fifty30.",
                      ),
                    for (final f in list) ...[
                      _FriendCard(
                        friend: f,
                        onSettle: (amount) => _run(() async {
                          final left = await repo.settleFriend(f.id, amountPaise: amount);
                          return left.owedPaise == 0
                              ? '${f.name} paid you back. All settled.'
                              : '${f.name} paid back ${formatPaise(amount ?? 0)}; ${formatPaise(left.owedPaise)} to go.';
                        }),
                        onRemove: () => _run(() async {
                          await repo.deleteFriend(f.id);
                          return '${f.name} removed.';
                        }),
                      ),
                      const SizedBox(height: 12),
                    ],
                  ];
                },
              ),
              AppCard(
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _name,
                        maxLength: 50,
                        textCapitalization: TextCapitalization.words,
                        decoration: fieldDecoration(context, 'Add a friend', hint: 'Asha'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton(
                      onPressed: () {
                        final name = _name.text.trim();
                        if (name.isEmpty) return;
                        _run(() async {
                          final friend = await repo.addFriend(name);
                          _name.clear();
                          return '${friend.name} added.';
                        });
                      },
                      child: const Text('Add'),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FriendCard extends ConsumerStatefulWidget {
  const _FriendCard({required this.friend, required this.onSettle, required this.onRemove});

  final Friend friend;

  /// null settles everything.
  final void Function(int? amountPaise) onSettle;
  final VoidCallback onRemove;

  @override
  ConsumerState<_FriendCard> createState() => _FriendCardState();
}

class _FriendCardState extends ConsumerState<_FriendCard> {
  final _part = TextEditingController();
  List<FriendEntry>? _history;
  bool _open = false;

  @override
  void dispose() {
    _part.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    setState(() => _open = !_open);
    if (_open && _history == null) {
      try {
        final history = await ref.read(repositoryProvider).friendHistory(widget.friend.id);
        if (mounted) setState(() => _history = history);
      } on ApiException {
        if (mounted) setState(() => _history = const []);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final f = widget.friend;
    final part = parseRupeesToPaise(_part.text);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              CircleAvatar(
                backgroundColor: p.track,
                foregroundColor: p.text,
                child: Text(f.name.substring(0, 1).toUpperCase()),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(f.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                    Text(
                      f.owedPaise > 0
                          ? 'Owes you ${formatPaise(f.owedPaise)}'
                          : f.owedPaise < 0
                              ? 'Paid you ${formatPaise(-f.owedPaise)} more than they owe'
                              : 'All settled',
                      style: TextStyle(color: f.owedPaise > 0 ? p.wantText : p.muted, fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (f.owedPaise > 0) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: () => widget.onSettle(null), child: const Text('Settle up')),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _part,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: fieldDecoration(context, 'Part paid back', prefixText: '₹ '),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: part == null || part < 1 || part > f.owedPaise
                      ? null
                      : () {
                          _part.clear();
                          widget.onSettle(part);
                        },
                  child: const Text('Paid part'),
                ),
              ],
            ),
          ],
          Row(
            children: [
              TextButton(onPressed: _toggle, child: Text(_open ? 'Hide history' : 'History')),
              const Spacer(),
              if (f.owedPaise <= 0)
                TextButton(
                  onPressed: widget.onRemove,
                  style: TextButton.styleFrom(foregroundColor: p.danger),
                  child: const Text('Remove'),
                ),
            ],
          ),
          if (_open)
            if (_history case final history?)
              if (history.isEmpty)
                Text('Nothing yet.', style: TextStyle(color: p.muted))
              else
                for (final h in history)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('${h.paidBack ? 'Paid you back' : h.description ?? ''} · ${formatDate(h.date)}'),
                        ),
                        Text('${h.paidBack ? '−' : '+'}${formatPaise(h.amountPaise)}',
                            style: TextStyle(fontWeight: FontWeight.w600, color: h.paidBack ? p.saveText : p.text)),
                      ],
                    ),
                  )
            else
              const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}

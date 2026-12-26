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

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

String _monthName(String ym) {
  final parts = ym.split('-');
  return '${_months[int.parse(parts[1]) - 1]} ${parts[0].substring(2)}';
}

/// Net worth: what you have minus what you owe, plus what friends owe you. Balances are typed in;
/// expenses paid from an account move its balance until the next one is typed.
class NetWorthScreen extends ConsumerWidget {
  const NetWorthScreen({super.key});

  Future<void> _edit(BuildContext context, WidgetRef ref, [Account? account]) async {
    final message = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _AccountSheet(account: account),
    );
    if (message != null && context.mounted) {
      refreshAll(ref);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final data = ref.watch(netWorthProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Net worth')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _edit(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Add account'),
      ),
      body: SafeArea(
        top: false,
        child: RefreshIndicator(
          onRefresh: () async => ref.invalidate(netWorthProvider),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 96),
            children: data.when<List<Widget>>(
              loading: () => [const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()))],
              error: (e, _) => [ErrorText(e.toString())],
              data: (n) {
                final have = [for (final a in n.accounts) if (!a.kind.owed) a];
                final owe = [for (final a in n.accounts) if (a.kind.owed) a];
                Widget group(String title, int total, List<Account> list) => Padding(
                      padding: const EdgeInsets.only(top: 12),
                      child: AppCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(children: [
                              Expanded(child: Text(title, style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                              Text(formatPaise(total), style: const TextStyle(fontWeight: FontWeight.w700)),
                            ]),
                            for (final a in list)
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                                subtitle: Text(
                                  '${a.kind.label} · typed ${formatPaiseShort(a.typedPaise)} on ${formatDate(a.typedOn)}'
                                  '${a.spentSincePaise > 0 ? ', ${formatPaiseShort(a.spentSincePaise)} spent from it since' : ''}',
                                ),
                                trailing: Text(formatPaise(a.balancePaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                                onTap: () => _edit(context, ref, a),
                              ),
                          ],
                        ),
                      ),
                    );
                return [
                  Text('What you have, minus what you owe. Type balances from your bank app now and then.',
                      style: TextStyle(color: p.muted)),
                  const SizedBox(height: 12),
                  AppCard(
                    color: p.hero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Net worth', style: TextStyle(color: p.heroMuted, fontWeight: FontWeight.w600)),
                        const SizedBox(height: 4),
                        Text(formatPaise(n.netWorthPaise),
                            style: text.headlineMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: n.netWorthPaise < 0 ? const Color(0xFFFF8A80) : p.heroText)),
                        const SizedBox(height: 8),
                        Text(
                          'You have ${formatPaiseShort(n.assetsPaise)} · you owe ${formatPaiseShort(n.liabilitiesPaise)}'
                          '${n.friendsOwePaise > 0 ? ' · friends owe you ${formatPaiseShort(n.friendsOwePaise)}' : ''}',
                          style: TextStyle(color: p.heroMuted),
                        ),
                      ],
                    ),
                  ),
                  if (n.history.length > 1) ...[
                    const SizedBox(height: 12),
                    AppCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Month by month', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                          const SizedBox(height: 12),
                          Semantics(
                            label: [for (final h in n.history) '${_monthName(h.month)}: ${formatPaise(h.netWorthPaise)}']
                                .join(', '),
                            excludeSemantics: true,
                            child: SizedBox(
                              height: 140,
                              width: double.infinity,
                              child: CustomPaint(painter: _LinePainter([for (final h in n.history) h.netWorthPaise], p.save, p.track)),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(_monthName(n.history.first.month), style: TextStyle(color: p.muted, fontSize: 12)),
                              Text(_monthName(n.history.last.month), style: TextStyle(color: p.muted, fontSize: 12)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                  if (n.accounts.isEmpty) ...[
                    const SizedBox(height: 12),
                    EmptyState(
                      icon: Icons.account_balance_outlined,
                      title: 'No accounts yet',
                      body: 'Add your bank accounts, cash, investments, and any card or loan you owe on.',
                      action: 'Add account',
                      onAction: () => _edit(context, ref),
                    ),
                  ] else ...[
                    const SizedBox(height: 8),
                    Text('Tip: pick "Paid from" when you add an expense, and that balance goes down by itself.',
                        style: TextStyle(color: p.muted, fontSize: 13)),
                  ],
                  if (have.isNotEmpty) group('You have', n.assetsPaise, have),
                  if (owe.isNotEmpty) group('You owe', n.liabilitiesPaise, owe),
                ];
              },
            ),
          ),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.values, this.color, this.track);

  final List<int> values;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.length < 2) return;
    final high = values.reduce((a, b) => a > b ? a : b);
    final low = values.reduce((a, b) => a < b ? a : b);
    final span = (high - low) == 0 ? 1 : high - low;
    double x(int i) => size.width * i / (values.length - 1);
    double y(int v) => 8 + (size.height - 16) * (1 - (v - low) / span);
    canvas.drawLine(Offset(0, size.height - 1), Offset(size.width, size.height - 1), Paint()..color = track);
    final path = Path()..moveTo(x(0), y(values[0]));
    for (var i = 1; i < values.length; i++) {
      path.lineTo(x(i), y(values[i]));
    }
    canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..strokeJoin = StrokeJoin.round);
    canvas.drawCircle(Offset(x(values.length - 1), y(values.last)), 4, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.values != values || old.color != color;
}

class _AccountSheet extends ConsumerStatefulWidget {
  const _AccountSheet({this.account});

  final Account? account;

  @override
  ConsumerState<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<_AccountSheet> {
  late final _name = TextEditingController(text: widget.account?.name ?? '');
  late final _balance = TextEditingController(
      text: widget.account == null ? '' : (widget.account!.balancePaise / 100).toStringAsFixed(2).replaceAll('.00', ''));
  late AccountKind _kind = widget.account?.kind ?? AccountKind.bank;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    final raw = _balance.text.trim();
    final negative = raw.startsWith('-');
    final paise = parseRupeesToPaise(negative ? raw.substring(1) : raw);
    if (name.isEmpty || paise == null) {
      setState(() => _error = name.isEmpty ? 'Give it a name' : 'Enter the balance in rupees');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(repositoryProvider)
          .saveAccount(id: widget.account?.id, name: name, kind: _kind, balancePaise: negative ? -paise : paise);
      if (mounted) Navigator.of(context).pop(widget.account == null ? '$name added.' : '$name saved.');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final account = widget.account!;
    try {
      await ref.read(repositoryProvider).deleteAccount(account.id);
      if (mounted) Navigator.of(context).pop('${account.name} removed. Expenses paid from it stay.');
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.account == null ? 'Add an account' : 'Update ${widget.account!.name}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              maxLength: 50,
              textCapitalization: TextCapitalization.words,
              decoration: fieldDecoration(context, 'Name', hint: 'HDFC savings'),
            ),
            DropdownButtonFormField<AccountKind>(
              initialValue: _kind,
              isExpanded: true,
              decoration: fieldDecoration(context, 'Kind'),
              items: [
                for (final k in AccountKind.values)
                  DropdownMenuItem(value: k, child: Text(k.owed ? '${k.label} (owed)' : k.label)),
              ],
              onChanged: (k) => setState(() => _kind = k ?? _kind),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _balance,
              keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
              decoration: fieldDecoration(context, _kind.owed ? 'Amount owed today' : 'Balance today', prefixText: '₹ '),
            ),
            if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : _save,
              child: Text(_busy ? 'Saving…' : widget.account == null ? 'Add account' : 'Save'),
            ),
            if (widget.account != null) ...[
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy ? null : _delete,
                style: TextButton.styleFrom(foregroundColor: p.danger),
                child: const Text('Remove this account'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

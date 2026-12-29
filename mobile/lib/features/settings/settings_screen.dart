import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config.dart';
import '../../core/app_lock.dart';
import '../../core/app_update.dart';
import '../../core/incoming.dart';
import '../../core/dates.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/device_prefs.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';
import '../../widgets/update_prompt.dart';

/// Salary, split, bonus, savings, pay day, name, look, and resetting or deleting the account:
/// the same settings as the website, with the same rules (the server checks them again).
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const Scaffold();
    final me = session.me;
    final cycle = ref.watch(currentCycleProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
          children: [
            _NameCard(me: me),
            ...cycle.when(
              data: (c) => [_SalaryCard(cycle: c), _SplitCard(cycle: c), _BonusCard(cycle: c)],
              loading: () => [const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))],
              error: (e, _) => [AppCard(child: ErrorText(e.toString()))],
            ),
            _OpeningBalanceCard(me: me),
            _PayDayCard(me: me),
            const _AppearanceCard(),
            const _DeviceCard(),
            const _PasswordActionCard(deleteAccount: false),
            const _PasswordActionCard(deleteAccount: true),
            const _AboutCard(),
          ].expand((w) => [w, const SizedBox(height: 12)]).toList(),
        ),
      ),
    );
  }
}

/// A card with a title, a hint, its fields, one Save button and the outcome line.
class _SettingCard extends StatelessWidget {
  const _SettingCard({
    required this.title,
    required this.children,
    this.hint,
    this.onSave,
    this.busy = false,
    this.error,
    this.status,
  });

  final String title;
  final String? hint;
  final List<Widget> children;
  final VoidCallback? onSave;
  final bool busy;
  final String? error;
  final String? status;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          if (hint != null) ...[const SizedBox(height: 4), Text(hint!, style: TextStyle(color: p.muted, fontSize: 13))],
          const SizedBox(height: 12),
          ...children,
          if (error != null) ...[const SizedBox(height: 8), ErrorText(error!)],
          if (status != null) ...[
            const SizedBox(height: 8),
            Semantics(liveRegion: true, child: Text(status!, style: TextStyle(color: p.success, fontWeight: FontWeight.w600))),
          ],
          if (onSave != null || busy) ...[
            const SizedBox(height: 12),
            FilledButton(onPressed: busy ? null : onSave, child: Text(busy ? 'Saving…' : 'Save')),
          ],
        ],
      ),
    );
  }
}

/// Shared busy/error/status handling for the cards.
mixin _Saving<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  bool busy = false;
  String? error;
  String? status;

  Future<void> save(Future<void> Function() action, String done) async {
    setState(() {
      busy = true;
      error = null;
      status = null;
    });
    try {
      await action();
      if (mounted) setState(() => status = done);
    } on ApiException catch (e) {
      if (mounted) setState(() => error = e.message);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  /// After a change to the cycle: every number on Home depends on it.
  void cycleChanged() {
    ref.invalidate(currentCycleProvider);
    refreshAll(ref);
  }
}

TextField _moneyField(BuildContext context, TextEditingController controller, String label, {String? helper}) =>
    TextField(
      controller: controller,
      decoration: fieldDecoration(context, label, prefixText: '₹ ', helper: helper),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
    );

String _plain(int paise) {
  final fraction = paise % 100;
  return fraction == 0 ? '${paise ~/ 100}' : '${paise ~/ 100}.${fraction.toString().padLeft(2, '0')}';
}

class _NameCard extends ConsumerStatefulWidget {
  const _NameCard({required this.me});

  final Me me;

  @override
  ConsumerState<_NameCard> createState() => _NameCardState();
}

class _NameCardState extends ConsumerState<_NameCard> with _Saving {
  late final _name = TextEditingController(text: widget.me.name ?? '');
  late bool _show = widget.me.showName;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SettingCard(
      title: 'Profile',
      hint: 'Signed in as ${widget.me.email}',
      busy: busy,
      error: error,
      status: status,
      onSave: () {
        final name = _name.text.trim();
        if (name.runes.length > 50) {
          setState(() => error = 'Name must be at most 50 characters');
          return;
        }
        save(() async {
          await ref.read(repositoryProvider).changeName(name, _show);
          await ref.read(sessionProvider.notifier).reload();
        }, 'Saved.');
      },
      children: [
        TextField(
          controller: _name,
          decoration: fieldDecoration(context, 'Your name'),
          textCapitalization: TextCapitalization.words,
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Show my name in the greeting'),
          value: _show,
          onChanged: (v) => setState(() => _show = v),
        ),
      ],
    );
  }
}

class _SalaryCard extends ConsumerStatefulWidget {
  const _SalaryCard({required this.cycle});

  final Cycle cycle;

  @override
  ConsumerState<_SalaryCard> createState() => _SalaryCardState();
}

class _SalaryCardState extends ConsumerState<_SalaryCard> with _Saving {
  late final _salary = TextEditingController(text: _plain(widget.cycle.salaryPaise));

  @override
  void dispose() {
    _salary.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SettingCard(
      title: 'Salary',
      hint: 'Take-home pay for this cycle (${formatDate(widget.cycle.periodStart)} – '
          '${formatDate(widget.cycle.periodEnd)}). Later cycles use it too; past ones keep theirs.',
      busy: busy,
      error: error,
      status: status,
      onSave: () {
        final paise = parseRupeesToPaise(_salary.text);
        if (paise == null || paise < 100 || paise > 1000000000) {
          setState(() => error = 'Enter a salary between ₹1 and ₹1,00,00,000, with at most 2 decimals');
          return;
        }
        save(() async {
          await ref.read(repositoryProvider).changeSalaryFromSettings(paise);
          cycleChanged();
        }, 'Salary saved.');
      },
      children: [_moneyField(context, _salary, 'Monthly take-home salary')],
    );
  }
}

class _SplitCard extends ConsumerStatefulWidget {
  const _SplitCard({required this.cycle});

  final Cycle cycle;

  @override
  ConsumerState<_SplitCard> createState() => _SplitCardState();
}

class _SplitCardState extends ConsumerState<_SplitCard> with _Saving {
  late SplitPreset? _split = SplitPreset.of(widget.cycle);

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final current = SplitPreset.of(widget.cycle);
    return _SettingCard(
      title: 'Split',
      hint: 'How this cycle and later ones are divided. Past cycles keep theirs.',
      busy: busy,
      error: error,
      status: status,
      onSave: _split == null || _split == current
          ? null
          : () => save(() async {
                await ref.read(repositoryProvider).changeSplit(_split!);
                cycleChanged();
              }, 'Split saved.'),
      children: [
        for (final option in SplitPreset.values)
          ListTile(
            contentPadding: EdgeInsets.zero,
            selected: option == _split,
            selectedColor: p.text,
            leading: Icon(option == _split ? Icons.check_circle : Icons.circle_outlined),
            title: Text('${option.label} · ${option.ratio}', style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(option.description, style: TextStyle(color: p.muted, fontSize: 13)),
            onTap: () => setState(() => _split = option),
          ),
      ],
    );
  }
}

class _BonusCard extends ConsumerStatefulWidget {
  const _BonusCard({required this.cycle});

  final Cycle cycle;

  @override
  ConsumerState<_BonusCard> createState() => _BonusCardState();
}

class _BonusCardState extends ConsumerState<_BonusCard> with _Saving {
  late final _bonus =
      TextEditingController(text: widget.cycle.bonusPaise == 0 ? '' : _plain(widget.cycle.bonusPaise));

  @override
  void dispose() {
    _bonus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SettingCard(
      title: 'Bonus this cycle',
      hint: 'Extra money for this cycle only, split like your salary. Leave empty to remove it.',
      busy: busy,
      error: error,
      status: status,
      onSave: () {
        final text = _bonus.text.trim();
        final paise = text.isEmpty ? 0 : parseRupeesToPaise(text);
        if (paise == null || paise < 0 || paise > 1000000000) {
          setState(() => error = 'Enter a bonus up to ₹1,00,00,000, with at most 2 decimals');
          return;
        }
        save(() async {
          await ref.read(repositoryProvider).changeBonus(paise);
          cycleChanged();
        }, paise == 0 ? 'Bonus removed.' : 'Bonus saved.');
      },
      children: [_moneyField(context, _bonus, 'Bonus')],
    );
  }
}

class _OpeningBalanceCard extends ConsumerStatefulWidget {
  const _OpeningBalanceCard({required this.me});

  final Me me;

  @override
  ConsumerState<_OpeningBalanceCard> createState() => _OpeningBalanceCardState();
}

class _OpeningBalanceCardState extends ConsumerState<_OpeningBalanceCard> with _Saving {
  late final _amount = TextEditingController(
      text: widget.me.openingBalancePaise == null ? '' : _plain(widget.me.openingBalancePaise!));

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _SettingCard(
      title: 'Savings you already had',
      hint: 'Added to your total savings in reports. It never changes a cycle\'s plan. Leave empty to remove it.',
      busy: busy,
      error: error,
      status: status,
      onSave: () {
        final text = _amount.text.trim();
        final paise = text.isEmpty ? null : parseRupeesToPaise(text);
        if (text.isNotEmpty && (paise == null || paise > 100000000000)) {
          setState(() => error = 'Enter an amount up to ₹10,00,00,00,000, with at most 2 decimals');
          return;
        }
        save(() async {
          await ref.read(repositoryProvider).changeOpeningBalance(paise);
          await ref.read(sessionProvider.notifier).reload();
        }, 'Saved.');
      },
      children: [_moneyField(context, _amount, 'Opening balance')],
    );
  }
}

class _PayDayCard extends ConsumerStatefulWidget {
  const _PayDayCard({required this.me});

  final Me me;

  @override
  ConsumerState<_PayDayCard> createState() => _PayDayCardState();
}

class _PayDayCardState extends ConsumerState<_PayDayCard> with _Saving {
  late int _day = widget.me.pendingPayDay ?? widget.me.payDay ?? 1;

  @override
  Widget build(BuildContext context) {
    final me = widget.me;
    final p = Palette.of(context);
    final waiting = me.pendingPayDay != null && me.pendingPayDayFrom != null;
    final unchanged = _day == (me.pendingPayDay ?? me.payDay);
    return _SettingCard(
      title: 'Pay day',
      hint: 'A change waits one full cycle, so no cycle is cut short. Choosing your current pay day '
          'cancels a waiting change.',
      busy: busy,
      error: error,
      status: status,
      onSave: unchanged
          ? null
          : () => save(() async {
                await ref.read(repositoryProvider).changePayDay(_day);
                await ref.read(sessionProvider.notifier).reload();
                ref.invalidate(currentCycleProvider);
              }, _day == me.payDay ? 'Change cancelled.' : 'Change scheduled.'),
      children: [
        Text('Now: the ${me.payDay} of each month', style: const TextStyle(fontWeight: FontWeight.w600)),
        if (waiting)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Changing to the ${me.pendingPayDay} from ${formatDate(me.pendingPayDayFrom!)}',
                style: TextStyle(color: p.needText, fontWeight: FontWeight.w600)),
          ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          initialValue: _day,
          decoration: fieldDecoration(context, 'New pay day'),
          items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('$d'))],
          onChanged: (d) => setState(() => _day = d ?? _day),
        ),
      ],
    );
  }
}

class _AppearanceCard extends ConsumerWidget {
  const _AppearanceCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(themeModeProvider);
    return _SettingCard(
      title: 'Appearance',
      hint: 'System follows your phone. Saved on this phone only.',
      children: [
        SegmentedButton<ThemeMode>(
          segments: const [
            ButtonSegment(value: ThemeMode.system, label: Text('System')),
            ButtonSegment(value: ThemeMode.light, label: Text('Light')),
            ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
          ],
          selected: {mode},
          showSelectedIcon: false,
          onSelectionChanged: (s) => ref.read(themeModeProvider.notifier).set(s.first),
        ),
      ],
    );
  }
}

/// Choices kept on this phone only.
class _DeviceCard extends ConsumerWidget {
  const _DeviceCard();

  /// Both ways need the owner: turning it on proves the lock works, and turning it off stops
  /// someone holding an unlocked phone from removing it.
  static Future<void> _setAppLock(BuildContext context, WidgetRef ref, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    if (on && !await AppLock.available()) {
      messenger.showSnackBar(const SnackBar(content: Text('Set a screen lock on your phone first, then turn this on.')));
      return;
    }
    final ok = await AppLock.confirm(on ? 'Turn on App lock' : 'Turn off App lock');
    if (!ok) return;
    ref.read(devicePrefsProvider.notifier).update((p) => p.copyWith(appLock: on));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(devicePrefsProvider);
    final notifier = ref.read(devicePrefsProvider.notifier);
    Widget toggle(String title, String subtitle, bool value, DevicePrefs Function(DevicePrefs, bool) change) =>
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          subtitle: Text(subtitle),
          value: value,
          onChanged: (on) => notifier.update((p) => change(p, on)),
        );
    return _SettingCard(
      title: 'On this phone',
      hint: 'Saved on this phone only.',
      children: [
        toggle('Swipe expenses', 'Swipe a row left to delete it, right to edit it.', prefs.swipeActions,
            (p, on) => p.copyWith(swipeActions: on)),
        toggle('Vibrate when you add an expense', 'A short buzz when it is saved.', prefs.vibrate,
            (p, on) => p.copyWith(vibrate: on)),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('App lock'),
          subtitle: const Text('Ask for your fingerprint or phone PIN when Fifty30 opens.'),
          value: prefs.appLock,
          onChanged: (on) => _setAppLock(context, ref, on),
        ),
      ],
    );
  }
}

/// Reset data or Delete account: both open a password form first.
class _PasswordActionCard extends ConsumerStatefulWidget {
  const _PasswordActionCard({required this.deleteAccount});

  final bool deleteAccount;

  @override
  ConsumerState<_PasswordActionCard> createState() => _PasswordActionCardState();
}

class _PasswordActionCardState extends ConsumerState<_PasswordActionCard> {
  final _password = TextEditingController();
  bool _open = false;
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    if (_password.text.isEmpty) {
      setState(() => _error = 'Enter your password');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final repository = ref.read(repositoryProvider);
    final session = ref.read(sessionProvider.notifier);
    try {
      if (widget.deleteAccount) {
        final deleteAfter = await repository.requestDeletion(_password.text);
        await session.accountDeleted(deleteAfter);
      } else {
        await repository.resetData(_password.text);
        await ref.read(pendingProvider.notifier).clearAll();
        refreshCategories(ref);
        ref.invalidate(currentCycleProvider);
        // payDay is now empty, so the app goes back to setup.
        await session.reload();
      }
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
    final delete = widget.deleteAccount;
    return AppCard(
      color: p.dangerSoft,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(delete ? 'Delete account' : 'Reset data',
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            delete
                ? 'Deletes your account and everything in it. You are signed out everywhere, and the data '
                    'is deleted after 7 days. Logging in before then cancels it.'
                : 'Deletes all your expenses, categories, cycles, recurring payments, salary and pay day, '
                    'then starts setup again. Your account, name, password and notification settings stay. '
                    'This cannot be undone.',
            style: TextStyle(color: p.text2, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (!_open)
            OutlinedButton(
              style: OutlinedButton.styleFrom(foregroundColor: p.danger, side: BorderSide(color: p.danger)),
              onPressed: () => setState(() => _open = true),
              child: Text(delete ? 'Delete account…' : 'Reset data…'),
            )
          else ...[
            TextField(
              controller: _password,
              obscureText: !_show,
              autofillHints: const [AutofillHints.password],
              decoration: fieldDecoration(context, 'Your password').copyWith(
                suffixIcon: IconButton(
                  tooltip: _show ? 'Hide password' : 'Show password',
                  icon: Icon(_show ? Icons.visibility_off_outlined : Icons.visibility_outlined),
                  onPressed: () => setState(() => _show = !_show),
                ),
              ),
            ),
            if (_error != null) ...[const SizedBox(height: 8), ErrorText(_error!)],
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: p.danger),
                    onPressed: _busy ? null : _confirm,
                    child: Text(_busy
                        ? (delete ? 'Deleting…' : 'Resetting…')
                        : (delete ? 'Delete my account' : 'Reset everything')),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _open = false;
                              _password.clear();
                              _error = null;
                            }),
                    child: Text(delete ? 'Keep my account' : 'Keep my data'),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Privacy, terms, deleting an account and contact (the website's public pages, in the browser),
/// and the open-source licences of the libraries the app uses.
class _AboutCard extends ConsumerWidget {
  const _AboutCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget link(IconData icon, String title, String path) => ListTile(
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => IncomingIntents.instance.openUrl('$siteBase$path'),
        );
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('About', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.system_update_outlined),
            title: const Text('Check for updates'),
            subtitle: Text(appVersion.isEmpty ? 'Development build' : 'Version $appVersion'),
            onTap: () => offerUpdate(context, ref, manual: true),
          ),
          link(Icons.privacy_tip_outlined, 'Privacy policy', '/privacy'),
          link(Icons.description_outlined, 'Terms of use', '/terms'),
          link(Icons.person_remove_outlined, 'Delete your account', '/delete-account'),
          link(Icons.mail_outline, 'Contact', '/contact'),
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.code),
            title: const Text('Open-source licences'),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => showLicensePage(context: context, applicationName: 'Fifty30'),
          ),
        ],
      ),
    );
  }
}

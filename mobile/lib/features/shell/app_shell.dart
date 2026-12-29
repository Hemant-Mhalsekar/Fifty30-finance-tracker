import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/app_update.dart';
import '../../core/budget.dart';
import '../../core/incoming.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../widgets/update_prompt.dart';
import '../add/add_expense_screen.dart';

/// The bottom bar (Home, Expenses, More) and the Add button, around every main screen.
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  late final AppLifecycleListener _lifecycle;

  static const _tabs = ['/', '/expenses', '/reports', '/more'];

  @override
  void initState() {
    super.initState();
    // Back in the front after a while: send waiting expenses and show fresh numbers.
    _lifecycle = AppLifecycleListener(onResume: () {
      ref.read(pendingProvider.notifier).sync();
      refreshAll(ref);
      _offerUpdate();
    });
    // A newer version on GitHub Releases? Asked once a day, a moment after the first screen shows.
    if (appVersion.isNotEmpty) Future<void>.delayed(const Duration(seconds: 3), _offerUpdate);
    final push = ref.read(pushServiceProvider);
    push.sync();
    _taps = push.taps.listen(_open);
    // A notification tapped while the app was closed started it: go where it pointed.
    final launch = push.takeLaunchPath();
    if (launch != null) WidgetsBinding.instance.addPostFrameCallback((_) => _open(launch));
    // A message shared to Fifty30, or the "Add by voice" shortcut: open Smart add with it.
    _incoming = IncomingIntents.instance.stream.listen(_openSmartAdd);
    IncomingIntents.instance.take().then((item) {
      if (item != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openSmartAdd(item));
    });
    _report = ref.listenManual<AsyncValue<CycleReport>>(reportProvider, (_, next) {
      if (next.value case final r?) _updateWidget(r);
    }, fireImmediately: true);
  }

  void _offerUpdate() {
    if (mounted) offerUpdate(context, ref);
  }

  late final ProviderSubscription<AsyncValue<CycleReport>> _report;

  late final StreamSubscription<String> _taps;
  late final StreamSubscription<Incoming> _incoming;

  void _openSmartAdd(Incoming item) {
    if (!mounted) return;
    // The widget's Add button opens Add expense; everything else opens Smart add.
    if (item.add) {
      context.push('/add');
    } else {
      context.push('/smart-add', extra: item);
    }
  }

  // The home screen widget shows what Home shows: what you can spend today.
  void _updateWidget(CycleReport r) {
    final left = r.needs.remainingPaise + r.wants.remainingPaise;
    final daysLeft = r.daysRemaining + 1;
    IncomingIntents.instance.updateWidget(
      amount: formatPaiseShort(dailyAllowancePaise(r)),
      detail: left < 0
          ? 'Over plan by ${formatPaiseShort(-left)} · ${paceStatus(r).label}'
          : '${formatPaiseShort(left)} left, $daysLeft ${daysLeft == 1 ? 'day' : 'days'} to go · ${paceStatus(r).label}',
      over: left < 0,
    );
  }

  void _open(String path) {
    if (!mounted) return;
    refreshAll(ref);
    // Screens outside the bottom bar open on top, so Back returns to where you were.
    if (const ['/add', '/settings', '/recurring', '/categories', '/budgets'].contains(path)) {
      context.push(path);
    } else {
      context.go(path);
    }
  }

  @override
  void dispose() {
    _report.close();
    // Signed out: the widget stops showing this person's numbers.
    IncomingIntents.instance.updateWidget();
    _lifecycle.dispose();
    _taps.cancel();
    _incoming.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final index = _tabs.indexWhere((t) => t == '/' ? widget.location == '/' : widget.location.startsWith(t));
    final session = ref.watch(sessionProvider);
    final demo = session is SignedIn && session.me.demo;
    final p = Palette.of(context);
    // The bar's slots: Home, Expenses, Add (opens the sheet, never selected), Reports, More.
    final selected = index < 0 ? 0 : (index < 2 ? index : index + 1);
    return Scaffold(
      body: demo ? _DemoFrame(child: widget.child) : widget.child,
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: (i) {
          if (i == 2) {
            // A sheet over the screen you're on, so adding feels instant.
            showAddExpenseSheet(context);
          } else {
            context.go(_tabs[i < 2 ? i : i - 1]);
          }
        },
        destinations: [
          const NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Home'),
          const NavigationDestination(
              icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Expenses'),
          NavigationDestination(
            icon: Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(color: p.hero, shape: BoxShape.circle),
              child: Icon(Icons.add, color: p.heroText, size: 28),
            ),
            label: 'Add',
            tooltip: 'Add expense',
          ),
          const NavigationDestination(
              icon: Icon(Icons.insights_outlined), selectedIcon: Icon(Icons.insights), label: 'Reports'),
          const NavigationDestination(icon: Icon(Icons.more_horiz), label: 'More'),
        ],
      ),
    );
  }
}

/// The demo account's banner above every main screen: what this is, and the way out.
class _DemoFrame extends ConsumerWidget {
  const _DemoFrame({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = Palette.of(context);
    return Column(
      children: [
        Material(
          color: p.warnBg,
          child: SafeArea(
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
              child: Row(
                children: [
                  const Expanded(
                    child: Text.rich(TextSpan(children: [
                      TextSpan(text: 'Demo account. ', style: TextStyle(fontWeight: FontWeight.w700)),
                      TextSpan(text: 'Look around; nothing can be changed.'),
                    ])),
                  ),
                  TextButton(
                    onPressed: () => ref.read(sessionProvider.notifier).logout(),
                    child: const Text('Leave'),
                  ),
                ],
              ),
            ),
          ),
        ),
        // The banner already keeps clear of the status bar.
        Expanded(child: MediaQuery.removePadding(context: context, removeTop: true, child: child)),
      ],
    );
  }
}

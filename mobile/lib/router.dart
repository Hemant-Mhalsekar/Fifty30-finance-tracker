import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'core/incoming.dart';
import 'features/budgets/budgets_screen.dart';
import 'features/catch_payments/catch_payments_screen.dart';
import 'features/smart_add/smart_add_screen.dart';
import 'features/reports/reports_screen.dart';
import 'data/models.dart';
import 'features/auth/auth_screen.dart';
import 'features/categories/categories_screen.dart';
import 'features/recurring/recurring_screen.dart';
import 'features/recurring/subscriptions_screen.dart';
import 'features/settings/settings_screen.dart';
import 'features/add/add_expense_screen.dart';
import 'features/dashboard/dashboard_screen.dart';
import 'features/expenses/expenses_screen.dart';
import 'features/expenses/import_screen.dart';
import 'features/friends/friends_screen.dart';
import 'features/networth/net_worth_screen.dart';
import 'features/goals/goals_screen.dart';
import 'features/more/more_screen.dart';
import 'features/shell/app_shell.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/start/start_screen.dart';
import 'state/session.dart';
import 'widgets/appear.dart';

const _publicPaths = {'/login', '/register'};

final routerProvider = Provider<GoRouter>((ref) {
  final refresh = _SessionListenable();
  ref.listen<Session>(sessionProvider, (_, _) => refresh.ping());
  ref.onDispose(refresh.dispose);

  return GoRouter(
    initialLocation: '/start',
    refreshListenable: refresh,
    redirect: (context, state) {
      final session = ref.read(sessionProvider);
      final path = state.matchedLocation;
      switch (session) {
        case SessionStarting() || ServerUnavailable():
          return path == '/start' ? null : '/start';
        case SignedOut():
          return _publicPaths.contains(path) ? null : '/login';
        case SignedIn(:final me):
          if (!me.isSetUp) return path == '/onboarding' ? null : '/onboarding';
          if (path == '/start' || path == '/onboarding' || _publicPaths.contains(path)) return '/';
          return null;
      }
    },
    routes: [
      GoRoute(path: '/start', builder: (context, state) => const StartScreen()),
      GoRoute(path: '/login', builder: (context, state) => const AuthScreen(mode: AuthMode.login)),
      GoRoute(path: '/register', builder: (context, state) => const AuthScreen(mode: AuthMode.register)),
      GoRoute(path: '/onboarding', builder: (context, state) => const OnboardingScreen()),
      ShellRoute(
        builder: (context, state, child) => AppShell(location: state.matchedLocation, child: child),
        routes: [
          GoRoute(path: '/', pageBuilder: (context, state) => tabPage(child: const DashboardScreen())),
          GoRoute(
            path: '/expenses',
            pageBuilder: (context, state) {
              final q = state.uri.queryParameters;
              final linked = q.containsKey('categoryId') || q.containsKey('from') || q.containsKey('type') ||
                  q.containsKey('q');
              return tabPage(
                // A new link opens a fresh list with its filter.
                key: ValueKey(state.uri.toString()),
                child: ExpensesScreen(
                  key: ValueKey(state.uri.toString()),
                  initialFilter: linked
                      ? ExpenseFilter(
                          from: q['from'],
                          to: q['to'],
                          categoryId: q['categoryId'],
                          type: BudgetType.tryParse(q['type']),
                          query: q['q'] ?? '',
                        )
                      : null,
                ),
              );
            },
          ),
          GoRoute(
            path: '/reports',
            pageBuilder: (context, state) => tabPage(
              key: ValueKey(state.uri.toString()),
              child: ReportsScreen(
                key: ValueKey(state.uri.toString()),
                view: state.uri.queryParameters['view'],
                by: state.uri.queryParameters['by'],
              ),
            ),
          ),
          GoRoute(path: '/more', pageBuilder: (context, state) => tabPage(child: const MoreScreen())),
        ],
      ),
      GoRoute(path: '/add', builder: (context, state) => const AddExpenseScreen()),
      GoRoute(path: '/recurring', builder: (context, state) => const RecurringScreen()),
      GoRoute(path: '/subscriptions', builder: (context, state) => const SubscriptionsScreen()),
      GoRoute(path: '/import', builder: (context, state) => const ImportScreen()),
      GoRoute(path: '/friends', builder: (context, state) => const FriendsScreen()),
      GoRoute(path: '/net-worth', builder: (context, state) => const NetWorthScreen()),
      GoRoute(path: '/categories', builder: (context, state) => const CategoriesScreen()),
      GoRoute(path: '/settings', builder: (context, state) => const SettingsScreen()),
      GoRoute(path: '/budgets', builder: (context, state) => const BudgetsScreen()),
      GoRoute(path: '/goals', builder: (context, state) => const GoalsScreen()),
      GoRoute(path: '/catch-payments', builder: (context, state) => const CatchPaymentsScreen()),
      GoRoute(
        path: '/smart-add',
        builder: (context, state) {
          final incoming = state.extra is Incoming ? state.extra as Incoming : null;
          return SmartAddScreen(
            text: incoming?.text,
            voice: incoming?.voice ?? state.uri.queryParameters['voice'] == '1',
            scan: state.uri.queryParameters['scan'] == '1',
            imagePath: incoming?.imagePath,
          );
        },
      ),
    ],
  );
});

class _SessionListenable extends ChangeNotifier {
  void ping() => notifyListeners();
}

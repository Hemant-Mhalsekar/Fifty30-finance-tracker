import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'features/auth/auth_screen.dart';
import 'features/home/home_screen.dart';
import 'features/onboarding/onboarding_screen.dart';
import 'features/start/start_screen.dart';
import 'state/session.dart';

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
      GoRoute(path: '/', builder: (context, state) => const HomeScreen()),
    ],
  );
});

class _SessionListenable extends ChangeNotifier {
  void ping() => notifyListeners();
}

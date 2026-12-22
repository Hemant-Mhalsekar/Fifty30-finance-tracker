import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/api_client.dart';
import '../data/api_exception.dart';
import '../core/dates.dart';
import '../data/models.dart';
import 'data.dart';
import 'providers.dart';

/// Where the app is: starting up, signed out, signed in, or unable to reach the server.
sealed class Session {
  const Session();
}

class SessionStarting extends Session {
  const SessionStarting({this.slow = false});

  /// True once the server has taken a few seconds: it is probably waking up.
  final bool slow;
}

class SignedOut extends Session {
  const SignedOut({this.notice});

  /// A one-off line above the login form ("Your session ended…").
  final String? notice;
}

class SignedIn extends Session {
  const SignedIn(this.me, {this.flash});

  final Me me;

  /// A one-off message for the first screen after login (an account deletion was cancelled).
  final String? flash;
}

class ServerUnavailable extends Session {
  const ServerUnavailable({required this.offline, this.detail});

  final bool offline;

  /// What went wrong when it was not the network, shown small for bug reports.
  final String? detail;
}

final sessionProvider = NotifierProvider<SessionController, Session>(SessionController.new);

class SessionController extends Notifier<Session> {
  ApiClient get _api => ref.read(apiClientProvider);

  @override
  Session build() {
    _api.onLoggedOut = () {
      if (state is SignedIn) state = const SignedOut(notice: sessionEndedMessage);
    };
    Future.microtask(start);
    return const SessionStarting();
  }

  /// Wakes the server, then restores the saved session if there is one.
  Future<void> start() async {
    state = const SessionStarting();
    var done = false;
    Future<void>.delayed(const Duration(seconds: 4), () {
      if (!done && state is SessionStarting) state = const SessionStarting(slow: true);
    });
    try {
      final server = await _api.waitForServer();
      if (server != ServerState.up) {
        state = ServerUnavailable(offline: server == ServerState.offline);
        return;
      }
      if (!await _api.hasSession()) {
        state = const SignedOut();
        return;
      }
      state = SignedIn(await _loadMe());
    } on ApiException catch (e) {
      state = e.status == 401 ? const SignedOut() : ServerUnavailable(offline: e.isNetwork);
    } catch (e) {
      // Never stay on the loading screen: anything unexpected becomes a Try again screen.
      state = ServerUnavailable(offline: false, detail: e.runtimeType.toString());
    } finally {
      done = true;
    }
  }

  /// Throws ApiException with the server's message (shown under the form).
  Future<void> login(String email, String password) async {
    final restored = await _api.login(email.trim().toLowerCase(), password);
    state = SignedIn(await _loadMe(),
        flash: restored ? 'Welcome back. Your account will not be deleted.' : null);
  }

  Future<void> demo() async {
    await _api.demo();
    state = SignedIn(await _loadMe());
  }

  Future<void> register(String name, String email, String password) async {
    await _api.register(name.trim(), email.trim().toLowerCase(), password);
    state = SignedIn(await _loadMe());
  }

  Future<void> logout() async {
    // While still signed in: the server must stop sending this person's reminders to this phone.
    await ref.read(pushServiceProvider).beforeLogout();
    await _api.logout();
    state = const SignedOut();
  }

  /// After Delete account: the server has ended every session. Forget this phone's too, and
  /// say when the account goes and how to keep it.
  Future<void> accountDeleted(String deleteAfter) async {
    await ref.read(pendingProvider.notifier).clearAll();
    await ref.read(pushServiceProvider).beforeLogout();
    await _api.logout();
    state = SignedOut(
      notice: 'Your account and all its data will be deleted on ${formatDate(deleteAfter.substring(0, 10))}. '
          'Log in before then if you change your mind.',
    );
  }

  /// After setup or a settings change.
  Future<void> reload() async {
    state = SignedIn(await _loadMe());
  }

  void dismissFlash() {
    final current = state;
    if (current is SignedIn && current.flash != null) state = SignedIn(current.me);
  }

  Future<Me> _loadMe() async => Me.fromJson(await _api.get('/api/me') as Map<String, dynamic>);
}

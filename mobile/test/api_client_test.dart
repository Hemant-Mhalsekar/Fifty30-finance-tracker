import 'dart:async';
import 'dart:convert';

import 'package:fifty30/data/api_client.dart';
import 'package:fifty30/data/api_exception.dart';
import 'package:fifty30/data/token_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

http.Response json(int status, Object? body) =>
    http.Response.bytes(utf8.encode(body == null ? '' : jsonEncode(body)), status,
        headers: {'content-type': 'application/json'});

void main() {
  test('renews a missing access token once, shared by requests at the same moment', () async {
    var refreshes = 0;
    final seenAuth = <String?>[];
    final client = MockClient((request) async {
      if (request.url.path == '/api/auth/app/refresh') {
        refreshes++;
        expect(request.headers['Authorization'], isNull, reason: 'Sign-in calls never send a bearer token');
        expect(jsonDecode(request.body), {'refreshToken': 'r1'});
        return json(200, {'accessToken': 'a1', 'refreshToken': 'r2', 'accountRestored': false});
      }
      seenAuth.add(request.headers['Authorization']);
      return json(200, {'ok': true});
    });
    final tokens = MemoryTokenStore('r1');
    final api = ApiClient(baseUrl: 'https://api.test', tokens: tokens, client: client);

    await Future.wait([api.get('/api/me'), api.get('/api/categories')]);

    expect(refreshes, 1);
    expect(seenAuth, ['Bearer a1', 'Bearer a1']);
    // The new refresh token replaced the used one.
    expect(tokens.token, 'r2');
  });

  test('a 401 renews the token and repeats the request once', () async {
    var calls = 0;
    var refreshes = 0;
    final client = MockClient((request) async {
      if (request.url.path == '/api/auth/app/refresh') {
        refreshes++;
        // The first access token turns out to be refused (say, issued before a server restart).
        final access = refreshes == 1 ? 'stale' : 'fresh';
        return json(200, {'accessToken': access, 'refreshToken': 'r$refreshes', 'accountRestored': false});
      }
      calls++;
      return request.headers['Authorization'] == 'Bearer fresh'
          ? json(200, {'id': 'u1'})
          : json(401, {'message': 'Missing or invalid access token'});
    });
    final api = ApiClient(baseUrl: 'https://api.test', tokens: MemoryTokenStore('r0'), client: client);

    expect(await api.get('/api/me'), {'id': 'u1'});
    expect(calls, 2);
    expect(refreshes, 2);
  });

  test('a refused refresh token ends the session and forgets it', () async {
    final client = MockClient((request) async => json(401, {'message': 'Invalid refresh token'}));
    final tokens = MemoryTokenStore('stolen-or-expired');
    final api = ApiClient(baseUrl: 'https://api.test', tokens: tokens, client: client);
    var loggedOut = false;
    api.onLoggedOut = () => loggedOut = true;

    await expectLater(api.get('/api/me'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 401)));
    expect(loggedOut, isTrue);
    expect(tokens.token, isNull);
  });

  test('a network error during refresh is retried once with the same token, and keeps the session', () async {
    final sent = <String>[];
    final client = MockClient((request) async {
      sent.add(jsonDecode(request.body)['refreshToken'] as String);
      throw http.ClientException('Connection reset');
    });
    final tokens = MemoryTokenStore('r1');
    final api = ApiClient(baseUrl: 'https://api.test', tokens: tokens, client: client, retryDelay: Duration.zero);

    await expectLater(api.get('/api/me'), throwsA(isA<ApiException>().having((e) => e.status, 'status', 503)));
    expect(sent, ['r1', 'r1']);
    expect(tokens.token, 'r1', reason: 'Not logged out for a network problem');
  });

  test("shows the server's message, and a plain one for a sleeping server", () async {
    final client = MockClient((request) async {
      if (request.url.path == '/api/auth/app/login') {
        return json(401, {'error': 'Unauthorized', 'message': 'Invalid email or password'});
      }
      return http.Response('', 504);
    });
    final api = ApiClient(baseUrl: 'https://api.test', tokens: MemoryTokenStore(), client: client);

    await expectLater(api.login('a@b.c', 'wrong'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Invalid email or password')));
    expect(await api.waitForServer(timeout: Duration.zero), ServerState.down);
  });

  test('the wake-up check accepts the plain-text answer of /api/ping', () async {
    final client = MockClient((request) async {
      // Like Spring: 406 unless the client accepts text/plain.
      final accept = request.headers['Accept'] ?? '';
      return accept.contains('*/*') || accept.contains('text/plain')
          ? http.Response('ok', 200, headers: {'content-type': 'text/plain'})
          : http.Response('', 406);
    });
    final api = ApiClient(baseUrl: 'https://api.test', tokens: MemoryTokenStore(), client: client);
    expect(await api.waitForServer(timeout: Duration.zero), ServerState.up);
  });

  test('a sleeping server that does not answer in time is not mistaken for no internet', () async {
    var calls = 0;
    final client = MockClient((request) async {
      calls++;
      throw TimeoutException('No answer yet');
    });
    final api = ApiClient(baseUrl: 'https://api.test', tokens: MemoryTokenStore(), client: client);
    // Several timeouts in a row: still waiting, then "down" at the deadline, never "offline".
    expect(await api.waitForServer(timeout: const Duration(seconds: 4)), ServerState.down);
    expect(calls, greaterThanOrEqualTo(2));
  });

  test('Try the demo signs in without a password and keeps the refresh token', () async {
    final client = MockClient((request) async {
      expect(request.url.path, '/api/auth/app/demo');
      expect(request.headers['Authorization'], isNull, reason: 'Sign-in calls never send a bearer token');
      return json(200, {'accessToken': 'a1', 'refreshToken': 'demo-r1', 'accountRestored': false});
    });
    final tokens = MemoryTokenStore();
    await ApiClient(baseUrl: 'https://api.test', tokens: tokens, client: client).demo();
    expect(tokens.token, 'demo-r1');
  });
}

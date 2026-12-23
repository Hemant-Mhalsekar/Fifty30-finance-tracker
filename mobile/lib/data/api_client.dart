import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'token_store.dart';

enum RefreshResult { ok, loggedOut, unreachable }

/// A file sent as multipart form data (Smart add's photo of a bill).
class Upload {
  const Upload(this.field, this.bytes, this.filename);

  final String field;
  final List<int> bytes;
  final String filename;
}

enum ServerState { up, down, offline }

/// Talks JSON to the Fifty30 API. Keeps the 15-minute access token in memory and renews it with
/// the stored refresh token when it is missing or refused, then repeats the request once.
///
/// Renewal follows the same rules as the website: only one refresh at a time; a 4xx answer means
/// the session is over; a network error or 5xx is retried ONCE after 1.5 s with the same token
/// (the server allows one extra use within 2 minutes, for exactly this case) and otherwise
/// leaves the user signed in.
class ApiClient {
  ApiClient({
    required this.baseUrl,
    // A private named parameter: callers still write `tokens:`.
    required this._tokens,
    http.Client? client,
    this.retryDelay = const Duration(milliseconds: 1500),
  }) : _http = client ?? http.Client();

  final String baseUrl;
  final TokenStore _tokens;
  final http.Client _http;
  final Duration retryDelay;

  String? _accessToken;
  Future<RefreshResult>? _refreshing;

  /// Called when the server says the session is over (the app then shows the login screen).
  void Function()? onLoggedOut;

  static const _timeout = Duration(seconds: 30);
  static const _uploadTimeout = Duration(seconds: 60);

  Future<dynamic> get(String path) => _authorized('GET', path);

  /// The raw body of a file download (the CSV export). Errors are thrown like everywhere else.
  Future<Uint8List> getBytes(String path) async {
    final response = await _authorizedResponse('GET', path);
    if (response.statusCode >= 200 && response.statusCode < 300) return response.bodyBytes;
    _decode(response);
    throw const ApiException(0, 'Something went wrong');
  }

  Future<dynamic> post(String path, [Object? body]) => _authorized('POST', path, body);

  /// Sends [file] as multipart form data. Reading a photo takes the server a while, so it waits longer.
  Future<dynamic> upload(String path, Upload file) => _authorized('POST', path, file);

  Future<dynamic> put(String path, [Object? body]) => _authorized('PUT', path, body);

  Future<dynamic> delete(String path) => _authorized('DELETE', path);

  Future<dynamic> patch(String path, [Object? body]) => _authorized('PATCH', path, body);

  // ---- sign-in (no Authorization header: the server refuses an expired one before these run) ----

  /// Returns whether this login cancelled a scheduled account deletion.
  Future<bool> login(String email, String password) async {
    final json = _decode(await _raw('POST', '/api/auth/app/login', {'email': email, 'password': password}));
    await _keep(json as Map<String, dynamic>);
    return json['accountRestored'] == true;
  }

  /// "Try the demo": signs in to the shared, read-only demo account, no password.
  Future<void> demo() async {
    final json = _decode(await _raw('POST', '/api/auth/app/demo', null));
    await _keep(json as Map<String, dynamic>);
  }

  Future<void> register(String name, String email, String password) async {
    final json =
        _decode(await _raw('POST', '/api/auth/app/register', {'name': name, 'email': email, 'password': password}));
    await _keep(json as Map<String, dynamic>);
  }

  /// Best effort: the token is forgotten on the phone whatever the server answers.
  Future<void> logout() async {
    final token = await _tokens.readRefreshToken();
    _accessToken = null;
    await _tokens.clear();
    if (token == null) return;
    try {
      await _raw('POST', '/api/auth/app/logout', {'refreshToken': token});
    } on ApiException {
      // Offline: the token stays valid on the server until it expires, but this phone no longer has it.
    }
  }

  Future<bool> hasSession() async => _accessToken != null || await _tokens.readRefreshToken() != null;

  /// Polls /api/ping every 3 s until the server answers, for up to [timeout]. The free server
  /// sleeps when idle and takes about two minutes to start.
  Future<ServerState> waitForServer({Duration timeout = const Duration(seconds: 180)}) async {
    final deadline = DateTime.now().add(timeout);
    var networkErrors = 0;
    while (true) {
      try {
        final response = await _raw('GET', '/api/ping', null, timeout: const Duration(seconds: 20));
        if (response.statusCode == 200) return ServerState.up;
        if (kDebugMode) debugPrint('Ping answered HTTP ${response.statusCode}');
        networkErrors = 0;
      } on ApiException catch (e) {
        // Two refused connections in a row: no internet. A timeout is not counted: a request to the
        // sleeping server can hang until it has started, which takes about two minutes.
        if (e.isNetwork && !e.timedOut) {
          if (++networkErrors >= 2) return ServerState.offline;
        } else {
          networkErrors = 0;
        }
      }
      if (DateTime.now().isAfter(deadline)) return ServerState.down;
      await Future<void>.delayed(const Duration(seconds: 3));
    }
  }

  // ---- internals ----

  Future<dynamic> _authorized(String method, String path, [Object? body]) async =>
      _decode(await _authorizedResponse(method, path, body));

  Future<http.Response> _authorizedResponse(String method, String path, [Object? body]) async {
    if (_accessToken == null) await _renewOrThrow();
    var response = await _raw(method, path, body, authorized: true);
    if (response.statusCode == 401) {
      await _renewOrThrow();
      response = await _raw(method, path, body, authorized: true);
    }
    return response;
  }

  Future<void> _renewOrThrow() async {
    switch (await refresh()) {
      case RefreshResult.ok:
        return;
      case RefreshResult.loggedOut:
        throw const ApiException(401, sessionEndedMessage);
      case RefreshResult.unreachable:
        throw const ApiException(503, serverUnreachableMessage);
    }
  }

  /// Renews the tokens. Callers at the same moment share one request, because sending the same
  /// refresh token twice in parallel would look like theft to the server.
  Future<RefreshResult> refresh() => _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<RefreshResult> _doRefresh() async {
    final token = await _tokens.readRefreshToken();
    if (token == null) return _loggedOut();
    for (var attempt = 0; attempt < 2; attempt++) {
      if (attempt > 0) await Future<void>.delayed(retryDelay);
      http.Response response;
      try {
        response = await _raw('POST', '/api/auth/app/refresh', {'refreshToken': token});
      } on ApiException {
        continue;
      }
      if (response.statusCode == 200) {
        try {
          await _keep(_decode(response) as Map<String, dynamic>);
          return RefreshResult.ok;
        } on Object {
          // A cut-off answer: try once more with the same token (within the server's grace).
          continue;
        }
      }
      if (response.statusCode >= 400 && response.statusCode < 500) return _loggedOut();
    }
    return RefreshResult.unreachable;
  }

  Future<RefreshResult> _loggedOut() async {
    _accessToken = null;
    await _tokens.clear();
    onLoggedOut?.call();
    return RefreshResult.loggedOut;
  }

  // The new refresh token is saved before the access token is used, so a crash in between
  // costs nothing: the old one still works once within the grace period.
  Future<void> _keep(Map<String, dynamic> json) async {
    final access = json['accessToken'];
    final refreshToken = json['refreshToken'];
    if (access is! String || refreshToken is! String) {
      throw const ApiException(502, serverUnreachableMessage);
    }
    await _tokens.saveRefreshToken(refreshToken);
    _accessToken = access;
  }

  Future<http.Response> _raw(String method, String path, Object? body,
      {bool authorized = false, Duration timeout = _timeout}) async {
    final uri = Uri.parse('$baseUrl$path');
    final http.BaseRequest request;
    if (body is Upload) {
      // Built afresh on every try: a multipart request can only be sent once.
      request = http.MultipartRequest(method, uri)
        ..files.add(http.MultipartFile.fromBytes(body.field, body.bytes, filename: body.filename));
      timeout = _uploadTimeout;
    } else {
      final plain = http.Request(method, uri);
      if (body != null) {
        plain.headers['Content-Type'] = 'application/json; charset=utf-8';
        plain.body = jsonEncode(body);
      }
      request = plain;
    }
    // JSON first, but anything else too: /api/ping answers plain text "ok", and a strict
    // "application/json" there gets 406 Not Acceptable.
    request.headers['Accept'] = 'application/json, */*;q=0.5';
    if (authorized && _accessToken != null) request.headers['Authorization'] = 'Bearer $_accessToken';
    try {
      return await http.Response.fromStream(await _http.send(request).timeout(timeout)).timeout(timeout);
    } on TimeoutException catch (e) {
      if (kDebugMode) debugPrint('API $method $path timed out after ${timeout.inSeconds} s: $e');
      throw const ApiException(0, noConnectionMessage, timedOut: true);
    } on Exception catch (e) {
      // ClientException, SocketException, HandshakeException and friends.
      // Debug builds say which one in the log (never the body or headers, which hold tokens).
      if (kDebugMode) debugPrint('API $method $path failed: ${e.runtimeType}: $e');
      throw const ApiException(0, noConnectionMessage);
    }
  }

  static dynamic _decode(http.Response response) {
    // Always UTF-8 (the ₹ sign), whatever the Content-Type says.
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    dynamic json;
    if (text.isNotEmpty) {
      try {
        json = jsonDecode(text);
      } on FormatException {
        json = null;
      }
    }
    final status = response.statusCode;
    if (status >= 200 && status < 300) return json;
    final message = json is Map && json['message'] is String ? json['message'] as String : null;
    throw ApiException(status, message ?? _fallbackMessage(status));
  }

  static String _fallbackMessage(int status) =>
      status == 502 || status == 503 || status == 504 ? serverUnreachableMessage : 'Something went wrong';
}

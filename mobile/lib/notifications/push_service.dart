import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../data/api_client.dart';
import '../data/api_exception.dart';
import '../data/key_value_store.dart';

/// Whether this phone gets notifications.
enum PushState {
  /// Firebase could not start on this phone (no Google Play services, say).
  unavailable,

  /// The server has no Firebase credentials.
  notSetUpOnServer,

  /// Android's permission was refused; only the phone's settings can change that.
  blocked,
  off,
  on,
}

/// Push notifications through Firebase Cloud Messaging. The server sends them; the app asks for
/// permission, tells the server this phone's token, shows them while the app is open (Android
/// does that itself when it is closed) and opens the right screen when one is tapped.
class PushService {
  PushService(this._api, this._store);

  final ApiClient _api;
  final KeyValueStore _store;
  final _local = FlutterLocalNotificationsPlugin();
  final _taps = StreamController<String>.broadcast();
  StreamSubscription<String>? _tokenRefresh;
  bool _firebaseReady = false;
  String? _launchPath;

  static const _enabledKey = 'fifty30.push.enabled';

  // The server sends to this channel (FcmSender.CHANNEL_ID); it must exist before the first one.
  static const channel = AndroidNotificationChannel(
    'reminders',
    'Reminders',
    description: 'Payments due, the evening reminder, budget alerts and the weekly summary.',
    importance: Importance.high,
  );

  /// App screens a tapped notification opens, as paths of this app.
  Stream<String> get taps => _taps.stream;

  /// The screen a tapped notification asked for when it started the app (read once).
  String? takeLaunchPath() {
    final path = _launchPath;
    _launchPath = null;
    return path;
  }

  /// Called once before the app starts. Never throws: without Firebase the app still works.
  Future<void> init() async {
    try {
      await Firebase.initializeApp();
      await _local.initialize(
        settings: const InitializationSettings(android: AndroidInitializationSettings('ic_stat_fifty30')),
        onDidReceiveNotificationResponse: (response) => _taps.add(appPath(response.payload)),
      );
      await _local
          .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(channel);
      FirebaseMessaging.onMessage.listen(_showWhileOpen);
      FirebaseMessaging.onMessageOpenedApp.listen((message) => _taps.add(appPath(message.data['url'] as String?)));
      final initial = await FirebaseMessaging.instance.getInitialMessage();
      final launch = await _local.getNotificationAppLaunchDetails();
      if (initial != null) {
        _launchPath = appPath(initial.data['url'] as String?);
      } else if (launch?.didNotificationLaunchApp == true) {
        _launchPath = appPath(launch!.notificationResponse?.payload);
      }
      _firebaseReady = true;
    } catch (e) {
      if (kDebugMode) debugPrint('Push unavailable: ${e.runtimeType}: $e');
    }
  }

  Future<PushState> state() async {
    if (!_firebaseReady) return PushState.unavailable;
    final status = await _api.get('/api/notifications/status') as Map<String, dynamic>;
    if (status['enabled'] != true) return PushState.notSetUpOnServer;
    final settings = await FirebaseMessaging.instance.getNotificationSettings();
    if (settings.authorizationStatus == AuthorizationStatus.denied) return PushState.blocked;
    return await _store.read(_enabledKey) == 'true' ? PushState.on : PushState.off;
  }

  /// Asks Android for permission (from a tap) and registers this phone with the server.
  Future<PushState> enable() async {
    if (!_firebaseReady) return PushState.unavailable;
    final settings = await FirebaseMessaging.instance.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) return PushState.blocked;
    await _register();
    await _store.write(_enabledKey, 'true');
    return PushState.on;
  }

  /// Server first, so nothing more is sent, then the token on the phone.
  Future<void> disable() async {
    await _store.remove(_enabledKey);
    await _unregister();
  }

  /// On every start while signed in: the token can change, and a shared phone must belong to
  /// whoever is signed in now.
  Future<void> sync() async {
    if (!_firebaseReady || await _store.read(_enabledKey) != 'true') return;
    try {
      await _register();
    } on ApiException {
      // Offline or the server is asleep: the next start tries again.
    }
  }

  /// Before logging out: a shared phone must not keep getting this person's reminders.
  /// Best effort and quick; the setting stays off for the next person.
  Future<void> beforeLogout() async {
    if (!_firebaseReady) return;
    await _store.remove(_enabledKey);
    try {
      await _unregister().timeout(const Duration(seconds: 3));
    } catch (_) {
      // The server forgets the token by itself once FCM reports it gone.
    }
  }

  /// Android 13+ asks before an app may show notifications ("Paid ₹450? Add it" needs it too).
  /// Returns whether they may be shown.
  Future<bool> allowNotifications() async {
    try {
      final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
      return await android?.requestNotificationsPermission() ?? true;
    } catch (_) {
      return true;
    }
  }

  Future<Map<String, dynamic>> sendTest() async =>
      await _api.post('/api/notifications/test') as Map<String, dynamic>;

  Future<void> _register() async {
    // The token API still works; its replacement (register/onRegistered, by installation id)
    // needs a manifest opt-in and different server sends, so it waits for a later change.
    // ignore: deprecated_member_use
    final token = await FirebaseMessaging.instance.getToken();
    if (token == null) throw const ApiException(0, 'Could not get a notification token from Google');
    await _api.post('/api/notifications/devices', {'token': token});
    // ignore: deprecated_member_use
    _tokenRefresh ??= FirebaseMessaging.instance.onTokenRefresh.listen((fresh) async {
      if (await _store.read(_enabledKey) != 'true') return;
      try {
        await _api.post('/api/notifications/devices', {'token': fresh});
      } on ApiException {
        // Sent again on the next start.
      }
    });
  }

  Future<void> _unregister() async {
    // ignore: deprecated_member_use
    final token = await FirebaseMessaging.instance.getToken();
    if (token != null) {
      try {
        await _api.post('/api/notifications/devices/remove', {'token': token});
      } on ApiException {
        // Signed out already or offline: deleting the token below still stops delivery.
      }
    }
    // ignore: deprecated_member_use
    await FirebaseMessaging.instance.deleteToken();
  }

  // Android shows notifications by itself only while the app is closed.
  Future<void> _showWhileOpen(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    final tag = message.data['tag'] as String?;
    await _local.show(
      id: (tag ?? message.messageId ?? notification.title ?? '').hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: 'ic_stat_fifty30',
          tag: tag,
        ),
      ),
      payload: message.data['url'] as String?,
    );
  }
}

/// Maps a path the server put in a notification to a screen of this app. Anything unknown opens
/// Home; nothing outside the app is ever followed.
String appPath(String? url) {
  if (url == null || !url.startsWith('/') || url.startsWith('//')) return '/';
  final uri = Uri.tryParse(url);
  if (uri == null) return '/';
  final path = uri.path;
  if (path == '/reports') {
    // Keep which report to open (the weekly reminder opens Trends by week), nothing else.
    final keep = {
      for (final k in const ['view', 'by'])
        if (uri.queryParameters[k] case final v? when RegExp(r'^[a-z]{1,12}$').hasMatch(v)) k: v,
    };
    return Uri(path: '/reports', queryParameters: keep.isEmpty ? null : keep).toString();
  }
  return switch (path) {
    '/add' => '/add',
    '/expenses' => '/expenses',
    '/settings' => '/settings',
    '/categories' => '/categories',
    '/budgets' => '/budgets',
    '/more' => '/more',
    // Due payments and the new cycle are on Home.
    _ => '/',
  };
}

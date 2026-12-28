import 'dart:async';

import 'package:flutter/services.dart';

/// Something handed to the app from outside: a message shared to Fifty30 ("Share → Fifty30" in
/// Messages), or the "Add by voice" shortcut on the app icon.
class Incoming {
  const Incoming.shared(String this.text)
      : voice = false,
        imagePath = null,
        add = false;
  const Incoming.voice()
      : text = null,
        voice = true,
        imagePath = null,
        add = false;

  /// The home screen widget's Add button: Add expense.
  const Incoming.add()
      : text = null,
        voice = false,
        imagePath = null,
        add = true;

  /// A screenshot or photo shared to Fifty30, already shrunk to a JPEG in the app's cache.
  const Incoming.image(String this.imagePath)
      : text = null,
        voice = false,
        add = false;

  final String? text;
  final bool voice;
  final String? imagePath;
  final bool add;
}

/// The bridge to MainActivity (android/app/src/main/kotlin/.../MainActivity.kt). What arrives while
/// nobody is signed in waits until the main screens ask for it.
class IncomingIntents {
  IncomingIntents._() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'incoming') {
        final item = _parse(call.arguments);
        if (item != null) {
          if (_stream.hasListener) {
            _stream.add(item);
          } else {
            _waiting = item;
          }
        }
      }
    });
  }

  static final instance = IncomingIntents._();

  static const _channel = MethodChannel('fifty30/incoming');
  final _stream = StreamController<Incoming>.broadcast();
  Incoming? _waiting;

  Stream<Incoming> get stream => _stream.stream;

  /// What started the app (or arrived before anyone listened), once.
  Future<Incoming?> take() async {
    final waiting = _waiting;
    _waiting = null;
    if (waiting != null) return waiting;
    try {
      return _parse(await _channel.invokeMethod<Object?>('initial'));
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Whether "Catch payments automatically" has notification access (Android Settings).
  Future<bool> listenerEnabled() async {
    try {
      return await _channel.invokeMethod<bool>('listenerEnabled') ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// The home screen widget's numbers; no [amount] means signed out. Does nothing off Android.
  Future<void> updateWidget({String? amount, String? detail, bool over = false}) async {
    try {
      await _channel.invokeMethod<void>('updateWidget', {'amount': amount, 'detail': detail, 'over': over});
    } on MissingPluginException {
      // Not on Android (tests).
    } on PlatformException {
      // No widget support: nothing to update.
    }
  }

  /// CSV import: Android's file picker. The file's text, or null when nothing was picked.
  /// Throws a [PlatformException] with a message when the file can't be read.
  Future<String?> pickCsv() async {
    try {
      return await _channel.invokeMethod<String>('pickCsv');
    } on MissingPluginException {
      return null;
    }
  }

  /// Payments caught from notifications that weren't added or ignored yet, newest first (kept on
  /// the phone for 7 days). Empty off Android.
  Future<List<CaughtPayment>> caughtPayments() async {
    try {
      final list = await _channel.invokeListMethod<Object?>('caughtPayments') ?? const [];
      return [
        for (final item in list)
          if (item is Map) CaughtPayment.fromMap(item),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// "Ignore", or added: it no longer waits on Home, and its notification goes too.
  Future<void> dismissCaught(int id) async {
    try {
      await _channel.invokeMethod<void>('dismissCaught', {'id': id});
    } on MissingPluginException {
      // Not on Android (tests).
    } on PlatformException {
      // Nothing to remove.
    }
  }

  /// "Read bank SMS directly": whether it's on, and whether Android allows Fifty30 to read SMS.
  Future<({bool on, bool allowed})> smsState() async {
    try {
      final map = await _channel.invokeMapMethod<String, Object?>('smsState') ?? const {};
      return (on: map['on'] == true, allowed: map['allowed'] == true);
    } on MissingPluginException {
      return (on: false, allowed: false);
    } on PlatformException {
      return (on: false, allowed: false);
    }
  }

  /// Turns "Read bank SMS directly" on (asking for the SMS permission first) or off. Whether it's on after.
  Future<bool> setSms(bool on) async {
    try {
      return await _channel.invokeMethod<bool>('setSms', {'on': on}) ?? false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  /// Whether battery saving can no longer stop Fifty30 in the background.
  Future<bool> keepsRunning() async {
    try {
      return await _channel.invokeMethod<bool>('keepsRunning') ?? true;
    } on MissingPluginException {
      return true;
    } on PlatformException {
      return true;
    }
  }

  /// Android's "Let Fifty30 always run in the background?" prompt.
  Future<void> keepRunning() async {
    try {
      await _channel.invokeMethod<void>('keepRunning');
    } on MissingPluginException {
      // Not on Android (tests).
    } on PlatformException {
      // Nothing to open on this phone.
    }
  }

  /// Opens a web page (the website's privacy or terms page) in the phone's browser.
  Future<void> openUrl(String url) async {
    try {
      await _channel.invokeMethod<void>('openUrl', {'url': url});
    } on MissingPluginException {
      // Not on Android (tests).
    } on PlatformException {
      // No browser on this phone.
    }
  }

  /// Opens Android's Notification access page, where Fifty30 is turned on.
  Future<void> openListenerSettings() async {
    try {
      await _channel.invokeMethod<void>('openListenerSettings');
    } on MissingPluginException {
      // Not on Android.
    } on PlatformException {
      // No such page on this phone.
    }
  }

  static Incoming? _parse(Object? arguments) {
    if (arguments is! Map) return null;
    final kind = arguments['kind'];
    if (kind == 'voice') return const Incoming.voice();
    if (kind == 'add') return const Incoming.add();
    final path = arguments['path'];
    if (kind == 'image' && path is String && path.isNotEmpty) return Incoming.image(path);
    final text = arguments['text'];
    if (kind == 'share' && text is String && text.trim().isNotEmpty) {
      // Same limit as the server: a long share is cut, not refused.
      final trimmed = text.trim();
      return Incoming.shared(trimmed.length > 1000 ? trimmed.substring(0, 1000) : trimmed);
    }
    return null;
  }
}

/// A payment spotted in a bank SMS or a UPI app's notification, waiting to be added.
class CaughtPayment {
  const CaughtPayment({required this.id, required this.amountPaise, required this.payee, required this.text, required this.at});

  factory CaughtPayment.fromMap(Map<Object?, Object?> map) => CaughtPayment(
        id: (map['id'] as num).toInt(),
        amountPaise: (map['amountPaise'] as num).toInt(),
        payee: map['payee'] as String?,
        text: map['text'] as String? ?? '',
        at: DateTime.fromMillisecondsSinceEpoch((map['at'] as num).toInt()),
      );

  final int id;
  final int amountPaise;
  final String? payee;

  /// The message it came from, handed to Smart add.
  final String text;
  final DateTime at;
}

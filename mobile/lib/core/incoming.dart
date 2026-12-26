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

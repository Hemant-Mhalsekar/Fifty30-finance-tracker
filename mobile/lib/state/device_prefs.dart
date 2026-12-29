import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'data.dart';

/// Choices that belong to this phone rather than the account, like the website's: hiding the top card's amounts,
/// swiping expense rows, vibrating on save, the app lock, and the first-run tips.
class DevicePrefs {
  const DevicePrefs({
    this.hideCardAmounts = false,
    this.swipeActions = true,
    this.vibrate = true,
    this.vibrateHintShown = false,
    this.appLock = false,
    this.tipsDismissed = false,
    this.sweptCycles = const [],
    this.updateCheckedOn = '',
    this.snoozedVersion = '',
    this.snoozedUntil = '',
  });

  /// The eye on Home's top card: hides that card's amounts only.
  final bool hideCardAmounts;
  final bool swipeActions;
  final bool vibrate;

  /// "Don't like the vibration?" is shown once, after the first save.
  final bool vibrateHintShown;
  final bool appLock;
  final bool tipsDismissed;

  /// Cycles whose leftover Wants money was moved to a goal or waved away (their start dates).
  final List<String> sweptCycles;

  /// The day the app last asked GitHub for a newer release ("2026-12-29"); once a day is enough.
  final String updateCheckedOn;

  /// "Later" on the update pop-up: that version isn't offered again until the day after [snoozedUntil].
  final String snoozedVersion;
  final String snoozedUntil;

  DevicePrefs copyWith({
    bool? hideCardAmounts,
    bool? swipeActions,
    bool? vibrate,
    bool? vibrateHintShown,
    bool? appLock,
    bool? tipsDismissed,
    List<String>? sweptCycles,
    String? updateCheckedOn,
    String? snoozedVersion,
    String? snoozedUntil,
  }) =>
      DevicePrefs(
        hideCardAmounts: hideCardAmounts ?? this.hideCardAmounts,
        swipeActions: swipeActions ?? this.swipeActions,
        vibrate: vibrate ?? this.vibrate,
        vibrateHintShown: vibrateHintShown ?? this.vibrateHintShown,
        appLock: appLock ?? this.appLock,
        tipsDismissed: tipsDismissed ?? this.tipsDismissed,
        sweptCycles: sweptCycles ?? this.sweptCycles,
        updateCheckedOn: updateCheckedOn ?? this.updateCheckedOn,
        snoozedVersion: snoozedVersion ?? this.snoozedVersion,
        snoozedUntil: snoozedUntil ?? this.snoozedUntil,
      );

  Map<String, Object> toJson() => {
        'sweptCycles': sweptCycles,
        'hideCardAmounts': hideCardAmounts,
        'swipeActions': swipeActions,
        'vibrate': vibrate,
        'vibrateHintShown': vibrateHintShown,
        'appLock': appLock,
        'tipsDismissed': tipsDismissed,
        'updateCheckedOn': updateCheckedOn,
        'snoozedVersion': snoozedVersion,
        'snoozedUntil': snoozedUntil,
      };

  factory DevicePrefs.fromJson(Map<String, dynamic> json) {
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    String text(String key) => json[key] is String ? json[key] as String : '';
    return DevicePrefs(
      hideCardAmounts: flag('hideCardAmounts', false),
      swipeActions: flag('swipeActions', true),
      vibrate: flag('vibrate', true),
      vibrateHintShown: flag('vibrateHintShown', false),
      appLock: flag('appLock', false),
      tipsDismissed: flag('tipsDismissed', false),
      updateCheckedOn: text('updateCheckedOn'),
      snoozedVersion: text('snoozedVersion'),
      snoozedUntil: text('snoozedUntil'),
      sweptCycles: [
        for (final c in json['sweptCycles'] is List ? json['sweptCycles'] as List : const []) if (c is String) c,
      ],
    );
  }
}

final devicePrefsProvider = NotifierProvider<DevicePrefsController, DevicePrefs>(DevicePrefsController.new);

class DevicePrefsController extends Notifier<DevicePrefs> {
  static const _key = 'fifty30.devicePrefs';

  @override
  DevicePrefs build() => const DevicePrefs();

  /// Reads the saved choices; main() waits for it, so hidden amounts never show on the first frame.
  Future<void> load() async {
    try {
      final saved = await ref.read(keyValueStoreProvider).read(_key);
      if (saved != null) _apply(DevicePrefs.fromJson(jsonDecode(saved) as Map<String, dynamic>));
    } on Object {
      // Unreadable or unavailable: keep the defaults.
    }
  }

  Future<void> update(DevicePrefs Function(DevicePrefs) change) async {
    _apply(change(state));
    await ref.read(keyValueStoreProvider).write(_key, jsonEncode(state.toJson()));
  }

  void _apply(DevicePrefs next) => state = next;
}

/// After an expense is saved: a short buzz when vibration is on, and once, where to turn it off.
void savedFeedback(BuildContext context, WidgetRef ref) {
  final prefs = ref.read(devicePrefsProvider);
  if (!prefs.vibrate) return;
  HapticFeedback.mediumImpact();
  if (prefs.vibrateHintShown) return;
  ref.read(devicePrefsProvider.notifier).update((p) => p.copyWith(vibrateHintShown: true));
  ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(
    content: Text("Don't like the vibration? Turn it off in Settings."),
    duration: Duration(seconds: 5),
  ));
}

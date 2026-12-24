import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import 'data.dart';

/// Choices that belong to this phone rather than the account, like the website's: hiding amounts,
/// swiping expense rows, vibrating on save, the app lock, and the first-run tips.
class DevicePrefs {
  const DevicePrefs({
    this.hideAmounts = false,
    this.swipeActions = true,
    this.vibrate = true,
    this.vibrateHintShown = false,
    this.appLock = false,
    this.tipsDismissed = false,
  });

  final bool hideAmounts;
  final bool swipeActions;
  final bool vibrate;

  /// "Don't like the vibration?" is shown once, after the first save.
  final bool vibrateHintShown;
  final bool appLock;
  final bool tipsDismissed;

  DevicePrefs copyWith({
    bool? hideAmounts,
    bool? swipeActions,
    bool? vibrate,
    bool? vibrateHintShown,
    bool? appLock,
    bool? tipsDismissed,
  }) =>
      DevicePrefs(
        hideAmounts: hideAmounts ?? this.hideAmounts,
        swipeActions: swipeActions ?? this.swipeActions,
        vibrate: vibrate ?? this.vibrate,
        vibrateHintShown: vibrateHintShown ?? this.vibrateHintShown,
        appLock: appLock ?? this.appLock,
        tipsDismissed: tipsDismissed ?? this.tipsDismissed,
      );

  Map<String, Object> toJson() => {
        'hideAmounts': hideAmounts,
        'swipeActions': swipeActions,
        'vibrate': vibrate,
        'vibrateHintShown': vibrateHintShown,
        'appLock': appLock,
        'tipsDismissed': tipsDismissed,
      };

  factory DevicePrefs.fromJson(Map<String, dynamic> json) {
    bool flag(String key, bool fallback) => json[key] is bool ? json[key] as bool : fallback;
    return DevicePrefs(
      hideAmounts: flag('hideAmounts', false),
      swipeActions: flag('swipeActions', true),
      vibrate: flag('vibrate', true),
      vibrateHintShown: flag('vibrateHintShown', false),
      appLock: flag('appLock', false),
      tipsDismissed: flag('tipsDismissed', false),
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

  void _apply(DevicePrefs next) {
    final redraw = next.hideAmounts != amountsHidden;
    amountsHidden = next.hideAmounts;
    state = next;
    if (redraw) redrawEverything();
  }
}

/// Every amount is drawn from [amountsHidden] while building, so after it changes the whole app is
/// built again, the screens under the current one included.
void redrawEverything() {
  void mark(Element element) {
    element.markNeedsBuild();
    element.visitChildren(mark);
  }

  WidgetsBinding.instance.rootElement?.visitChildren(mark);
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

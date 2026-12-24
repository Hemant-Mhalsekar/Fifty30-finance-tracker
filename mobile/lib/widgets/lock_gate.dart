import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_lock.dart';
import '../core/theme.dart';
import '../state/device_prefs.dart';

/// Covers the whole app with a lock screen when App lock is on: at start, and when coming back
/// after more than [_grace] away (a quick trip to copy an OTP or share a photo doesn't lock).
class LockGate extends ConsumerStatefulWidget {
  const LockGate({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LockGate> createState() => _LockGateState();
}

class _LockGateState extends ConsumerState<LockGate> with WidgetsBindingObserver {
  static const _grace = Duration(seconds: 30);

  late bool _locked;
  bool _asking = false;
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _locked = ref.read(devicePrefsProvider).appLock;
    if (_locked) WidgetsBinding.instance.addPostFrameCallback((_) => _unlock());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!ref.read(devicePrefsProvider).appLock) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      // The unlock prompt itself can hide the app for a moment; that isn't leaving.
      if (!_asking) _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final left = _leftAt;
      _leftAt = null;
      if (left != null && DateTime.now().difference(left) > _grace && !_locked) {
        setState(() => _locked = true);
        _unlock();
      }
    }
  }

  Future<void> _unlock() async {
    if (_asking) return;
    _asking = true;
    final ok = await AppLock.confirm('Unlock Fifty30');
    _asking = false;
    if (ok && mounted) setState(() => _locked = false);
  }

  @override
  Widget build(BuildContext context) {
    // Turning App lock off in Settings never locks; turning it on doesn't lock until next time.
    final on = ref.watch(devicePrefsProvider.select((p) => p.appLock));
    final locked = on && _locked;
    return Stack(
      children: [
        // Hidden from TalkBack and taps while locked, so nothing behind can be read.
        ExcludeSemantics(excluding: locked, child: AbsorbPointer(absorbing: locked, child: widget.child)),
        if (locked) Positioned.fill(child: _LockScreen(onUnlock: _unlock)),
      ],
    );
  }
}

class _LockScreen extends StatelessWidget {
  const _LockScreen({required this.onUnlock});

  final VoidCallback onUnlock;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    return Material(
      color: p.bg,
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_outline, size: 56, color: p.muted),
                const SizedBox(height: 16),
                Text('Fifty30 is locked', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                Text('Use your fingerprint or phone PIN to open it.',
                    textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                const SizedBox(height: 24),
                FilledButton.icon(
                  onPressed: onUnlock,
                  icon: const Icon(Icons.fingerprint),
                  label: const Text('Unlock'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';

/// Shown while the app wakes the server and restores the session, or when it cannot.
class StartScreen extends ConsumerWidget {
  const StartScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;

    final Widget body = switch (session) {
      ServerUnavailable(:final offline, :final detail) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(offline ? "You're offline." : 'Could not reach the server.',
                style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(
              offline
                  ? 'Fifty30 needs a connection to load your budget.'
                  : 'Check your connection and try again. The free server can take up to 3 minutes to wake up.',
              style: TextStyle(color: p.muted),
            ),
            if (detail != null) ...[
              const SizedBox(height: 8),
              Text('Error: $detail', style: TextStyle(color: p.muted, fontSize: 12)),
            ],
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => ref.read(sessionProvider.notifier).start(),
              child: const Text('Try again'),
            ),
          ],
        ),
      SessionStarting(:final slow) => Semantics(
          liveRegion: true,
          child: Row(
            children: [
              const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2.5)),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(slow ? 'Waking up the server…' : 'Loading…',
                        style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    if (slow) ...[
                      const SizedBox(height: 4),
                      Text('On the free hosting plan this can take up to 3 minutes.',
                          style: TextStyle(color: p.muted)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      // The router moves on from here at once.
      SignedOut() || SignedIn() => const SizedBox.shrink(),
    };

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const BrandLockup(),
              const SizedBox(height: 32),
              AppCard(child: body),
            ],
          ),
        ),
      ),
    );
  }
}

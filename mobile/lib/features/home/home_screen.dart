import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/dates.dart';
import '../../core/theme.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';

/// Placeholder until the dashboard (next milestone): proves sign-in, setup and the session work.
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider);
    if (session is! SignedIn) return const Scaffold();
    final me = session.me;
    final p = Palette.of(context);
    final name = me.showName ? firstName(me.name) : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(name == null ? greeting() : '${greeting()}, $name'),
        actions: [
          TextButton(
            onPressed: () => ref.read(sessionProvider.notifier).logout(),
            child: const Text('Log out'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            if (session.flash != null) ...[
              AppCard(
                color: p.saveSoft,
                child: Row(
                  children: [
                    Expanded(child: Text(session.flash!)),
                    TextButton(
                      onPressed: () => ref.read(sessionProvider.notifier).dismissFlash(),
                      child: const Text('OK'),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
            ],
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Signed in as ${me.email}', style: const TextStyle(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text('Pay day: ${me.payDay}', style: TextStyle(color: p.muted)),
                  const SizedBox(height: 6),
                  Text('The dashboard comes in the next milestone.', style: TextStyle(color: p.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

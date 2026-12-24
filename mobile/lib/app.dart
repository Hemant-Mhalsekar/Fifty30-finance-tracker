import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme.dart';
import 'router.dart';
import 'state/data.dart';
import 'widgets/lock_gate.dart';

class Fifty30App extends ConsumerWidget {
  const Fifty30App({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'Fifty30',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: ref.watch(themeModeProvider),
      routerConfig: ref.watch(routerProvider),
      scrollBehavior: const _NoStretchScrollBehavior(),
      builder: (context, child) => LockGate(child: child ?? const SizedBox.shrink()),
    );
  }
}

/// Android 12+ stretches the whole page when you pull past the top or bottom, which squashes the
/// text and cards. Lists simply stop at their ends instead; pull to refresh still works.
class _NoStretchScrollBehavior extends MaterialScrollBehavior {
  const _NoStretchScrollBehavior();

  @override
  Widget buildOverscrollIndicator(BuildContext context, Widget child, ScrollableDetails details) => child;
}

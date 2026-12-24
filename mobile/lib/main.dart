import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'state/data.dart';
import 'state/device_prefs.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  // The phone's own choices (hide amounts, app lock) before anything is drawn.
  await container.read(devicePrefsProvider.notifier).load();
  // Before the first frame, so a tapped notification that started the app is not missed.
  await container.read(pushServiceProvider).init();
  runApp(UncontrolledProviderScope(container: container, child: const Fifty30App()));
}

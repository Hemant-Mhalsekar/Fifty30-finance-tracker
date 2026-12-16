import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app.dart';
import 'state/data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final container = ProviderContainer();
  // Before the first frame, so a tapped notification that started the app is not missed.
  await container.read(pushServiceProvider).init();
  runApp(UncontrolledProviderScope(container: container, child: const Fifty30App()));
}

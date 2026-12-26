import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../widgets/app_card.dart';
import '../../widgets/smart_add_panel.dart';

/// Smart add on its own, for what comes from outside the app: Share → Fifty30 ([text]) and the
/// "Add by voice" shortcut on the app icon ([voice]). In the app it lives inside Add expense.
class SmartAddScreen extends StatelessWidget {
  const SmartAddScreen({super.key, this.text, this.voice = false, this.scan = false, this.imagePath});

  final String? text;
  final bool voice;

  /// Home's "Scan bill": the photo picker opens at once.
  final bool scan;

  /// A shared screenshot or photo, read straight away.
  final String? imagePath;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Add expense')),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            AppCard(
              child: SmartAddPanel(
                text: text,
                voice: voice,
                scan: scan,
                imagePath: imagePath,
                onFinished: (note) {
                  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(note)));
                  context.canPop() ? context.pop() : context.go('/');
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

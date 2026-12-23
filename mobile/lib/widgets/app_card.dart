import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'appear.dart';

/// The website's card: white (dark grey in dark mode), 20px corners, a hairline border.
class AppCard extends StatelessWidget {
  const AppCard({super.key, required this.child, this.padding = const EdgeInsets.all(20), this.color});

  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    // A Material (not a coloured box), so list rows inside show their tap ripple on the card.
    // It fades in the first time it is shown.
    return Appear(
      child: Material(
        color: color ?? p.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.border)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: double.infinity, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// A one-line error under a form, read out by screen readers.
class ErrorText extends StatelessWidget {
  const ErrorText(this.message, {super.key});

  final String message;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      liveRegion: true,
      child: Text(message, style: TextStyle(color: p.danger, fontWeight: FontWeight.w500)),
    );
  }
}

/// The wordmark: "Fifty30" with the 50 / 30 / 20 colours underneath.
class BrandLockup extends StatelessWidget {
  const BrandLockup({super.key});

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    Widget bar(Color c, int flex) => Expanded(
          flex: flex,
          child: Container(height: 6, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(3))),
        );
    return Semantics(
      label: 'Fifty30',
      excludeSemantics: true,
      child: SizedBox(
        width: 140,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Fifty30', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            Row(children: [bar(p.need, 50), const SizedBox(width: 3), bar(p.want, 30), const SizedBox(width: 3), bar(p.save, 20)]),
          ],
        ),
      ),
    );
  }
}

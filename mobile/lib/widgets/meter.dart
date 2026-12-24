import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'appear.dart';

/// A rounded bar filled in one or more colours, each a share (0..1) of the whole width.
class Meter extends StatelessWidget {
  const Meter({super.key, required this.parts, this.height = 8, this.semanticLabel, this.track});

  final List<({double share, Color color})> parts;

  /// The empty part; the palette's track unless given (a dark card uses a darker one).
  final Color? track;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    // Fills from empty the first time it is shown.
    return FillIn(builder: (context, t) => _bar(context, t));
  }

  Widget _bar(BuildContext context, double t) {
    final p = Palette.of(context);
    var used = 0.0;
    final children = <Widget>[];
    for (final part in parts) {
      final share = (part.share * t).clamp(0.0, 1.0 - used);
      used += share;
      if (share > 0) {
        children.add(Expanded(flex: (share * 1000).round(), child: Container(color: part.color)));
      }
    }
    if (used < 1) children.add(Expanded(flex: ((1 - used) * 1000).round(), child: const SizedBox()));
    return Semantics(
      label: semanticLabel,
      excludeSemantics: semanticLabel != null,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(height),
        child: Container(height: height, color: track ?? p.track, child: Row(children: children)),
      ),
    );
  }
}

/// A small rounded label: "On track", "80% used", "Waiting to send".
class Pill extends StatelessWidget {
  const Pill(this.text, {super.key, required this.background, required this.foreground});

  final String text;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(999)),
      child: Text(text, style: TextStyle(color: foreground, fontWeight: FontWeight.w600, fontSize: 12)),
    );
  }
}

/// A round icon tinted by budget type, used in expense rows.
class TypeBadge extends StatelessWidget {
  const TypeBadge({super.key, required this.background, required this.foreground, required this.icon});

  final Color background;
  final Color foreground;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Icon(icon, color: foreground, size: 20),
    );
  }
}

/// A category's emoji on the same round badge as [TypeBadge].
class EmojiBadge extends StatelessWidget {
  const EmojiBadge({super.key, required this.emoji, required this.background, this.size = 40});

  final String emoji;
  final Color background;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(color: background, shape: BoxShape.circle),
      child: Text(emoji, style: TextStyle(fontSize: size * 0.48)),
    );
  }
}

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/theme.dart';
import 'appear.dart';

/// The website's slice colours, in rank order: the biggest category first, then "the rest".
List<Color> sliceColors(BuildContext context) {
  final p = Palette.of(context);
  return [p.need, p.want, const Color(0xFF9275F5), const Color(0xFFF5AE3D), p.save, p.muted];
}

/// A ring chart. Decorative: the legend beside it carries every value as text, so it is hidden
/// from screen readers. It sweeps in from empty the first time it's shown.
class Donut extends StatelessWidget {
  const Donut({super.key, required this.slices, this.size = 160, this.thickness = 20, this.center});

  final List<({int value, Color color})> slices;
  final double size;
  final double thickness;
  final Widget? center;

  @override
  Widget build(BuildContext context) {
    final track = Palette.of(context).track;
    return ExcludeSemantics(
      child: SizedBox(
        width: size,
        height: size,
        child: FillIn(
          builder: (context, t) => CustomPaint(
            painter: _DonutPainter(slices: slices, thickness: thickness, track: track, progress: t),
            child: Center(child: center),
          ),
        ),
      ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter({required this.slices, required this.thickness, required this.track, required this.progress});

  final List<({int value, Color color})> slices;
  final double thickness;
  final Color track;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Rect.fromLTWH(thickness / 2, thickness / 2, size.width - thickness, size.height - thickness);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = thickness;
    canvas.drawArc(rect, 0, 2 * math.pi, false, paint..color = track);
    final total = slices.fold<int>(0, (t, s) => t + s.value);
    if (total <= 0) return;
    // A small gap between slices so neighbours stay apart.
    final gap = slices.length > 1 ? 0.02 : 0.0;
    var start = -math.pi / 2;
    for (final s in slices) {
      final sweep = s.value / total * 2 * math.pi * progress;
      if (sweep > gap) canvas.drawArc(rect, start, sweep - gap, false, paint..color = s.color);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) =>
      old.progress != progress || old.slices != slices || old.track != track || old.thickness != thickness;
}

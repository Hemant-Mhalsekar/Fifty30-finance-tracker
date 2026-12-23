import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/theme.dart';
import 'app_card.dart';
import 'appear.dart';

/// One month on the line: what was spent, the plan, and the text shown when it's tapped.
class MonthPoint {
  const MonthPoint({
    required this.label,
    required this.spentPaise,
    required this.planPaise,
    required this.detail,
    this.current = false,
  });

  final String label;
  final int spentPaise;
  final int planPaise;
  final String detail;

  /// The month under way: joined to the line dotted, with a hollow dot, since it isn't over.
  final bool current;
}

/// The website's "Spending month by month": spent as a line against the dashed plan. Tap a month
/// for its figures.
class MonthLineChart extends StatefulWidget {
  const MonthLineChart({super.key, required this.points, this.note});

  final List<MonthPoint> points;
  final String? note;

  @override
  State<MonthLineChart> createState() => _MonthLineChartState();
}

class _MonthLineChartState extends State<MonthLineChart> {
  int? _active;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final points = widget.points;
    final active = _active == null || _active! >= points.length ? null : points[_active!];
    final every = points.length > 7 ? 2 : 1;
    final current = points.indexWhere((m) => m.current);
    bool labelled(int i) => i == current || (i % every == 0 && (every == 1 || current < 0 || (i - current).abs() > 1));
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('Spending month by month', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          Text('Needs and wants against your plan. Tap a month.', style: TextStyle(color: p.muted, fontSize: 13)),
          if (widget.note != null) ...[
            const SizedBox(height: 6),
            Text(widget.note!, style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          const SizedBox(height: 12),
          Semantics(
            label: [
              for (final m in points)
                '${m.label}${m.current ? ' so far' : ''}: spent ${formatPaiseShort(m.spentPaise)} of ${formatPaiseShort(m.planPaise)}',
            ].join('. '),
            excludeSemantics: true,
            child: LayoutBuilder(
              builder: (context, box) => GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => setState(() {
                  final slot = box.maxWidth / points.length;
                  _active = (d.localPosition.dx / slot).floor().clamp(0, points.length - 1);
                }),
                child: SizedBox(
                  height: 170,
                  width: box.maxWidth,
                  child: FillIn(
                    builder: (context, t) => CustomPaint(
                      painter: _LinePainter(
                        points: points,
                        active: _active,
                        progress: t,
                        spent: p.want,
                        plan: p.muted,
                        grid: p.border,
                        surface: p.surface,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              for (var i = 0; i < points.length; i++)
                Expanded(
                  child: Text(
                    labelled(i) ? points[i].label : '',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontSize: 11,
                      color: points[i].current ? p.text : p.muted,
                      fontWeight: points[i].current ? FontWeight.w700 : FontWeight.w400,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            children: [
              _legend(p.want, 'Spent', p, dashed: false),
              _legend(p.muted, 'Needs + wants plan', p, dashed: true),
            ],
          ),
          if (active != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
              child: Text(active.detail, style: const TextStyle(fontSize: 13)),
            ),
          ],
        ],
      ),
    );
  }

  Widget _legend(Color color, String label, Palette p, {required bool dashed}) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 14, height: dashed ? 1.5 : 2.5, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
        ],
      );
}

class _LinePainter extends CustomPainter {
  _LinePainter({
    required this.points,
    required this.active,
    required this.progress,
    required this.spent,
    required this.plan,
    required this.grid,
    required this.surface,
  });

  final List<MonthPoint> points;
  final int? active;
  final double progress;
  final Color spent;
  final Color plan;
  final Color grid;
  final Color surface;

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;
    final top = points.fold<int>(1, (m, x) {
          final big = x.spentPaise > x.planPaise ? x.spentPaise : x.planPaise;
          return big > m ? big : m;
        }) *
        1.1;
    final slot = size.width / points.length;
    double x(int i) => slot * i + slot / 2;
    double y(int v) => size.height - v / top * size.height * progress;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k <= 4; k++) {
      canvas.drawLine(Offset(0, size.height * k / 4), Offset(size.width, size.height * k / 4), gridPaint);
    }
    if (active != null) {
      canvas.drawLine(Offset(x(active!), 0), Offset(x(active!), size.height), gridPaint..strokeWidth = 1.5);
    }
    void dashed(Offset a, Offset b, Paint paint) {
      final length = (b - a).distance;
      for (var d = 0.0; d < length; d += 10) {
        final end = d + 5 > length ? length : d + 5;
        canvas.drawLine(a + (b - a) * (d / length), a + (b - a) * (end / length), paint);
      }
    }

    final planPaint = Paint()
      ..color = plan
      ..strokeWidth = 1.5;
    for (var i = 1; i < points.length; i++) {
      dashed(Offset(x(i - 1), y(points[i - 1].planPaise)), Offset(x(i), y(points[i].planPaise)), planPaint);
    }
    final linePaint = Paint()
      ..color = spent
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (var i = 1; i < points.length; i++) {
      final a = Offset(x(i - 1), y(points[i - 1].spentPaise));
      final b = Offset(x(i), y(points[i].spentPaise));
      if (points[i].current) {
        dashed(a, b, linePaint);
      } else {
        canvas.drawLine(a, b, linePaint);
      }
    }
    for (var i = 0; i < points.length; i++) {
      final c = Offset(x(i), y(points[i].spentPaise));
      final r = i == active ? 6.0 : 4.0;
      if (points[i].current) {
        canvas.drawCircle(c, r, Paint()..color = surface);
        canvas.drawCircle(
            c,
            r,
            Paint()
              ..color = spent
              ..style = PaintingStyle.stroke
              ..strokeWidth = 2.5);
      } else {
        canvas.drawCircle(c, r, Paint()..color = spent);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.progress != progress || old.active != active || old.points != points;
}

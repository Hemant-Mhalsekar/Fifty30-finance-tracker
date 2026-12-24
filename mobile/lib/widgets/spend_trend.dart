import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../core/reports.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'app_card.dart';
import 'appear.dart';

/// One day of the cycle so far: needs + wants spent up to it, and where an even pace would be.
class TrendDay {
  const TrendDay(this.date, this.runningPaise, this.pacePaise);

  final String date;
  final int runningPaise;
  final int pacePaise;
}

/// Needs + wants as a running total from the cycle's first day to today (or its last day), and the
/// even pace through the needs + wants budget. Big one-off payments ([upFrontPaise], like rent) start
/// the pace, and only the rest is spread evenly. Same as the website's cycleDays.
List<TrendDay> trendDays(CycleReport report, String today, {int upFrontPaise = 0}) {
  final cycle = report.cycle;
  final budget = report.needs.allocatedPaise + report.wants.allocatedPaise;
  final upFront = upFrontPaise.clamp(0, budget < 0 ? 0 : budget);
  final total = daysBetween(cycle.periodStart, cycle.periodEnd);
  final last = today.compareTo(cycle.periodEnd) < 0 ? today : cycle.periodEnd;
  final byDate = <String, int>{};
  for (final r in report.daily) {
    if (r.type != BudgetType.investment) byDate[r.date] = (byDate[r.date] ?? 0) + r.spentPaise;
  }
  final days = <TrendDay>[];
  var running = 0;
  var index = 0;
  for (var d = cycle.periodStart; d.compareTo(last) <= 0; d = addDays(d, 1)) {
    running += byDate[d] ?? 0;
    index++;
    days.add(TrendDay(d, running, jsRound((upFront + (budget - upFront) * index / total) / 100) * 100));
  }
  return days;
}

/// The website's "Spending trend" card: spent so far against an even pace.
class SpendTrendCard extends StatelessWidget {
  const SpendTrendCard({super.key, required this.report, required this.today, this.upFrontPaise = 0});

  final CycleReport report;
  final String today;
  final int upFrontPaise;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final days = trendDays(report, today, upFrontPaise: upFrontPaise);
    final budget = report.needs.allocatedPaise + report.wants.allocatedPaise;
    final total = daysBetween(report.cycle.periodStart, report.cycle.periodEnd);
    final last = days.isEmpty ? null : days.last;
    final diff = last == null ? 0 : last.runningPaise - last.pacePaise;
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Expanded(child: Text('Spending trend', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              if (last != null) ...[
                const SizedBox(width: 8),
                // Flexible: with large text it wraps instead of pushing past the edge.
                Flexible(
                  child: Text(
                    '${formatPaiseShort(diff.abs())} ${diff > 0 ? 'over' : 'under'} pace',
                    textAlign: TextAlign.end,
                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: diff > 0 ? p.danger : p.saveText),
                  ),
                ),
              ],
            ],
          ),
          Text(
            'Needs + wants so far vs an even pace'
            '${upFrontPaise > 0 ? ', with big one-off payments like rent counted up front' : ''}',
            style: TextStyle(color: p.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          if (last == null)
            Text('This cycle has not started yet.', style: TextStyle(color: p.muted))
          else ...[
            Semantics(
              label: 'Needs and wants spent so far ${formatPaiseShort(last.runningPaise)}, '
                  'even pace by today ${formatPaiseShort(last.pacePaise)}, budget ${formatPaiseShort(budget)}.',
              excludeSemantics: true,
              child: SizedBox(
                height: 160,
                width: double.infinity,
                child: FillIn(
                  builder: (context, t) => CustomPaint(
                    painter: _TrendPainter(
                      days: days,
                      totalDays: total,
                      budget: budget,
                      upFront: upFrontPaise,
                      progress: t,
                      line: p.text,
                      pace: p.muted,
                      grid: p.border,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                Text(shortDate(report.cycle.periodStart), style: TextStyle(color: p.muted, fontSize: 11)),
                const Spacer(),
                Text(shortDate(report.cycle.periodEnd), style: TextStyle(color: p.muted, fontSize: 11)),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 14,
              children: [
                _legend(p.text, 'Spent so far', p),
                _legend(p.muted, 'Even pace', p),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _legend(Color color, String label, Palette p) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(width: 14, height: 2, color: color),
          const SizedBox(width: 6),
          Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
        ],
      );
}

class _TrendPainter extends CustomPainter {
  _TrendPainter({
    required this.days,
    required this.totalDays,
    required this.budget,
    required this.upFront,
    required this.progress,
    required this.line,
    required this.pace,
    required this.grid,
  });

  final List<TrendDay> days;
  final int totalDays;
  final int budget;
  final int upFront;
  final double progress;
  final Color line;
  final Color pace;
  final Color grid;

  @override
  void paint(Canvas canvas, Size size) {
    final top = [budget, days.last.runningPaise, 1].reduce((a, b) => a > b ? a : b) * 1.05;
    double x(int i) => totalDays <= 1 ? size.width / 2 : i / (totalDays - 1) * size.width;
    double y(num v) => size.height - v / top * size.height;
    final gridPaint = Paint()
      ..color = grid
      ..strokeWidth = 1;
    for (var k = 0; k <= 4; k++) {
      final gy = size.height * k / 4;
      canvas.drawLine(Offset(0, gy), Offset(size.width, gy), gridPaint);
    }
    // The even pace to the whole budget on the last day, dashed.
    final pacePaint = Paint()
      ..color = pace
      ..strokeWidth = 1.5;
    final start = Offset(x(0), y(upFront + (budget - upFront) / totalDays));
    final end = Offset(x(totalDays - 1), y(budget));
    const dash = 6.0;
    final length = (end - start).distance;
    for (var d = 0.0; d < length; d += dash * 2) {
      final a = start + (end - start) * (d / length);
      final b = start + (end - start) * ((d + dash).clamp(0, length) / length);
      canvas.drawLine(a, b, pacePaint);
    }
    // Spent so far, drawn in from the left the first time it's shown.
    final shown = (days.length * progress).ceil().clamp(1, days.length);
    final path = Path()..moveTo(x(0), y(days.first.runningPaise));
    for (var i = 1; i < shown; i++) {
      path.lineTo(x(i), y(days[i].runningPaise));
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 2.5
        ..style = PaintingStyle.stroke
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(Offset(x(shown - 1), y(days[shown - 1].runningPaise)), 4, Paint()..color = line);
  }

  @override
  bool shouldRepaint(_TrendPainter old) => old.progress != progress || old.days != days || old.line != line;
}

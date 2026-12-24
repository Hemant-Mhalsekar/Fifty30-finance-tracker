import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/money.dart';
import '../core/theme.dart';
import 'app_card.dart';

class ChartSegment {
  const ChartSegment(this.value, this.color);

  final int value;
  final Color color;
}

class ChartColumn {
  const ChartColumn({
    required this.label,
    required this.segments,
    required this.detailTitle,
    required this.detailLines,
    this.plan,
    this.topLabel,
    this.topNegative = false,
    this.strong = false,
  });

  final String label;

  /// Stacked from the bottom. A single negative segment hangs below the zero line.
  final List<ChartSegment> segments;

  /// A thin line across the column at this value (the plan).
  final int? plan;
  final String? topLabel;
  final bool topNegative;

  /// The column for now (this week, this cycle): its label is bold.
  final bool strong;

  /// Shown when the column is tapped.
  final String detailTitle;
  final List<String> detailLines;
}

class LegendItem {
  const LegendItem(this.name, this.color, {this.marker = false});

  final String name;
  final Color color;

  /// Drawn as a line, for the plan.
  final bool marker;
}

/// The website's column chart for a phone: stacked columns, an optional plan line, and a tap on a
/// column to see its figures.
class ColumnChart extends StatefulWidget {
  const ColumnChart({
    super.key,
    required this.title,
    required this.columns,
    this.subtitle,
    this.legend = const [],
    this.note,
    this.emptyText = 'Nothing to show yet.',
  });

  final String title;
  final String? subtitle;
  final List<ChartColumn> columns;
  final List<LegendItem> legend;
  final String? note;
  final String emptyText;

  @override
  State<ColumnChart> createState() => _ColumnChartState();
}

class _ColumnChartState extends State<ColumnChart> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final columns = widget.columns;
    const height = 160.0;

    var maxUp = 0;
    var maxDown = 0;
    for (final c in columns) {
      final up = c.segments.where((s) => s.value > 0).fold<int>(0, (t, s) => t + s.value);
      final down = c.segments.where((s) => s.value < 0).fold<int>(0, (t, s) => t - s.value);
      maxUp = math.max(maxUp, math.max(up, c.plan ?? 0));
      maxDown = math.max(maxDown, down);
    }
    final range = maxUp + maxDown;
    final scale = range > 0 ? height / range : 0.0;
    final zero = maxDown * scale;
    final selected = _selected != null && _selected! < columns.length ? columns[_selected!] : null;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
          if (widget.subtitle != null) Text(widget.subtitle!, style: TextStyle(color: p.muted, fontSize: 13)),
          if (widget.legend.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 4,
              children: [
                for (final item in widget.legend)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: item.marker ? 12 : 8,
                        height: item.marker ? 2 : 8,
                        decoration: BoxDecoration(
                          color: item.color,
                          shape: item.marker ? BoxShape.rectangle : BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Text(item.name, style: TextStyle(color: p.muted, fontSize: 12)),
                    ],
                  ),
              ],
            ),
          ],
          const SizedBox(height: 12),
          if (columns.isEmpty || range == 0)
            Text(widget.emptyText, style: TextStyle(color: p.muted))
          else ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (var i = 0; i < columns.length; i++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      label: '${columns[i].detailTitle}: ${columns[i].detailLines.join(', ')}',
                      excludeSemantics: true,
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _selected = _selected == i ? null : i),
                        child: _column(context, columns[i], height, scale, zero, i == _selected),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            if (selected != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: p.surface2, borderRadius: BorderRadius.circular(12)),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(selected.detailTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 4),
                    for (final line in selected.detailLines) Text(line, style: TextStyle(color: p.text2, fontSize: 13)),
                  ],
                ),
              )
            else
              Text('Tap a column to see its figures.', style: TextStyle(color: p.muted, fontSize: 12)),
          ],
          if (widget.note != null) ...[
            const SizedBox(height: 8),
            Text(widget.note!, style: TextStyle(color: p.muted, fontSize: 12)),
          ],
        ],
      ),
    );
  }

  Widget _column(BuildContext context, ChartColumn c, double height, double scale, double zero, bool selected) {
    final p = Palette.of(context);
    final bars = <Widget>[];
    var up = zero;
    var down = zero;
    for (final s in c.segments) {
      final h = s.value.abs() * scale;
      if (h <= 0) continue;
      if (s.value > 0) {
        bars.add(Positioned(bottom: up, left: 0, right: 0, height: h, child: ColoredBox(color: s.color)));
        up += h;
      } else {
        down -= h;
        bars.add(Positioned(bottom: down, left: 0, right: 0, height: h, child: ColoredBox(color: s.color)));
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Column(
        children: [
          Text(
            c.topLabel ?? '',
            maxLines: 1,
            overflow: TextOverflow.visible,
            softWrap: false,
            style: TextStyle(fontSize: 10, color: c.topNegative ? p.danger : p.muted, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          // At most 48 wide, so one or two columns don't fill the card like a block.
          Container(
            height: height,
            width: double.infinity,
            constraints: const BoxConstraints(maxWidth: 48),
            decoration: BoxDecoration(
              color: selected ? p.surface2 : null,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  left: 4,
                  right: 4,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: Stack(children: bars),
                  ),
                ),
                if (zero > 0)
                  Positioned(bottom: zero, left: 0, right: 0, height: 1, child: ColoredBox(color: p.border)),
                if (c.plan != null && c.plan! > 0)
                  Positioned(
                    bottom: zero + c.plan! * scale - 1,
                    left: 0,
                    right: 0,
                    height: 2,
                    child: ColoredBox(color: p.text),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            c.label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: TextStyle(fontSize: 11, fontWeight: c.strong ? FontWeight.w800 : FontWeight.w500),
          ),
        ],
      ),
    );
  }
}

/// A figure with a label and a note, in a grid of two.
class StatTile extends StatelessWidget {
  const StatTile({super.key, required this.label, required this.value, this.note, this.negative = false});

  final String label;
  final String value;
  final String? note;
  final bool negative;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return AppCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(color: p.muted, fontSize: 12)),
          const SizedBox(height: 4),
          Text(value, style: TextStyle(fontWeight: FontWeight.w800, fontSize: 20, color: negative ? p.danger : null)),
          if (note != null) ...[
            const SizedBox(height: 4),
            Text(note!, style: TextStyle(color: p.muted, fontSize: 12)),
          ],
        ],
      ),
    );
  }
}

/// Tiles two to a row.
class StatTiles extends StatelessWidget {
  const StatTiles(this.tiles, {super.key});

  final List<StatTile> tiles;

  @override
  Widget build(BuildContext context) {
    if (tiles.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 10) / 2;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [for (final t in tiles) SizedBox(width: width, child: t)],
        );
      },
    );
  }
}

/// A few plain sentences above a report.
class Insights extends StatelessWidget {
  const Insights(this.lines, {super.key});

  final List<String> lines;

  @override
  Widget build(BuildContext context) {
    if (lines.isEmpty) return const SizedBox.shrink();
    final p = Palette.of(context);
    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2, right: 8),
                    child: Icon(Icons.auto_awesome, size: 14, color: p.saveText),
                  ),
                  Expanded(child: Text(maskAmounts(line))),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

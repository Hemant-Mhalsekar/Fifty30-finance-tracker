import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../core/money.dart';
import '../core/reports.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'type_style.dart';

class CategoryBar {
  const CategoryBar({required this.name, required this.type, required this.amountPaise, this.comparePaise, this.path});

  final String name;
  final BudgetType type;
  final int amountPaise;

  /// The other cycle's amount; null when there is nothing to compare with.
  final int? comparePaise;

  /// Where a tap goes: the Expenses tab filtered to this category.
  final String? path;
}

/// Categories as bars, biggest first, with each one's share and a comparison, like the website.
class CategoryBars extends StatelessWidget {
  const CategoryBars({super.key, required this.rows, this.compareLabel = '', this.compareAsAmount = false, this.totalPaise});

  final List<CategoryBar> rows;

  /// "vs Nov 2026".
  final String compareLabel;

  /// Print the other figure plainly ("Nov 2026 ₹15,000"): right for a cycle still under way.
  final bool compareAsAmount;

  /// The whole when only the top rows are shown, so their shares stay true.
  final int? totalPaise;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final total = totalPaise ?? rows.fold<int>(0, (t, r) => t + r.amountPaise);
    final max = rows.fold<int>(1, (m, r) => r.amountPaise > m ? r.amountPaise : m);
    final other = compareLabel.replaceFirst(RegExp(r'^vs '), '');
    return Column(
      children: [
        for (final r in rows)
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: r.path == null ? null : () => context.go(r.path!),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  () {
                    final style = typeStyle(context, r.type);
                    return Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: style.soft, shape: BoxShape.circle),
                      child: Icon(style.icon, size: 17, color: style.text),
                    );
                  }(),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(child: Text(r.name, overflow: TextOverflow.ellipsis)),
                            Text(formatPaiseShort(r.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
                          ],
                        ),
                        const SizedBox(height: 5),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (r.amountPaise / max).clamp(0.02, 1.0),
                            minHeight: 6,
                            backgroundColor: p.track,
                            color: typeStyle(context, r.type).color,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 10,
                          children: [
                            Text('${total > 0 ? jsRound(r.amountPaise * 100 / total) : 0}% of the total',
                                style: TextStyle(color: p.muted, fontSize: 12)),
                            if (r.comparePaise != null) _compare(context, r, other),
                          ],
                        ),
                      ],
                    ),
                  ),
                  if (r.path != null) Icon(Icons.chevron_right, size: 18, color: p.muted),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _compare(BuildContext context, CategoryBar r, String other) {
    final p = Palette.of(context);
    final then = r.comparePaise!;
    if (compareAsAmount) {
      return Text(then == 0 ? 'none in $other' : '$other ${formatPaiseShort(then)}', style: TextStyle(color: p.muted, fontSize: 12));
    }
    final change = changePct(r.amountPaise, then);
    if (change == null) return Text('none in $other', style: TextStyle(color: p.muted, fontSize: 12));
    if (change == 0) return Text('same as $other', style: TextStyle(color: p.muted, fontSize: 12));
    return Text(
      '${change > 0 ? '▲' : '▼'} ${change.abs()}% $compareLabel (${formatPaiseShort(then)})',
      style: TextStyle(color: change > 0 ? p.danger : p.saveText, fontSize: 12, fontWeight: FontWeight.w600),
    );
  }
}

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../state/data.dart';
import 'app_card.dart';

/// The last finished cycle in 2–3 plain lines. Fifty30 works out every number; with AI on, the AI
/// only words them. Nothing until a finished cycle has expenses, or if loading fails (it's a bonus).
class CycleSummaryCard extends ConsumerWidget {
  const CycleSummaryCard({super.key, this.topGap = 0, this.bottomGap = 0});

  /// Space around it, only when it shows.
  final double topGap;
  final double bottomGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = ref.watch(cycleSummaryProvider).value;
    final cycle = summary?.cycle;
    if (summary == null || cycle == null || summary.lines.isEmpty) return const SizedBox.shrink();
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    return Padding(
      padding: EdgeInsets.only(top: topGap, bottom: bottomGap),
      child: AppCard(
        child: Semantics(
          container: true,
          label: 'Your last cycle',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.auto_awesome, size: 18, color: p.needText),
                  const SizedBox(width: 8),
                  Text('Your last cycle', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                ],
              ),
              const SizedBox(height: 2),
              Text('${formatDate(cycle.periodStart)} – ${formatDate(cycle.periodEnd)}',
                  style: TextStyle(color: p.muted)),
              const SizedBox(height: 10),
              for (final line in summary.lines)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('•  ', style: TextStyle(color: p.muted)),
                      Expanded(child: Text(maskAmounts(line))),
                    ],
                  ),
                ),
              if (summary.usedAi)
                Text('Written with AI from your own numbers.', style: text.bodySmall?.copyWith(color: p.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

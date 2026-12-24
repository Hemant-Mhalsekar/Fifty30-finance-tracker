import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/streak.dart';
import '../core/theme.dart';
import '../state/data.dart';
import 'app_card.dart';

const _letters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
const _names = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// Home: wants-free days in a row, and this week as seven dots. Hidden until something is logged.
class NoSpendStreakCard extends ConsumerWidget {
  const NoSpendStreakCard({super.key, this.topGap = 12});

  final double topGap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(weeklyProvider).value;
    final streak = data == null ? null : noSpendStreak(data, todayIst());
    if (streak == null) return const SizedBox.shrink();
    final p = Palette.of(context);
    final days = streak.days;
    final headline = days == 0
        ? 'No-spend streak'
        : '$days${streak.atLeast ? '+' : ''} no-spend ${days == 1 ? 'day' : 'days'} in a row';
    final line = streak.brokenToday
        ? 'You spent on wants today. A new streak starts tomorrow.'
        : days == 0
            ? 'Skip wants today to start one.'
            : 'Days with nothing spent on wants. Needs like rent and groceries don’t count.';

    return Padding(
      padding: EdgeInsets.only(top: topGap),
      child: AppCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: days > 0 ? const Color(0x2EF5AE3D) : p.surface2,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(Icons.local_fire_department_outlined,
                      color: days > 0 ? const Color(0xFFB45309) : p.muted, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(
                        header: true,
                        child: Text(headline, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                      ),
                      const SizedBox(height: 2),
                      Text(line, style: TextStyle(color: p.muted)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Semantics(
              label: 'This week: ${streak.clearThisWeek} no-spend ${streak.clearThisWeek == 1 ? 'day' : 'days'} so far',
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  for (var i = 0; i < 7; i++) _Day(letter: _letters[i], name: _names[i], state: streak.week[i].state),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Day extends StatelessWidget {
  const _Day({required this.letter, required this.name, required this.state});

  final String letter;
  final String name;
  final DayState state;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final (fill, edge, words) = switch (state) {
      DayState.clear => (p.save, p.save, 'nothing on wants'),
      DayState.spent => (p.wantSoft, p.want, 'spent on wants'),
      DayState.future => (Colors.transparent, p.border, 'still to come'),
      DayState.before => (Colors.transparent, p.border.withValues(alpha: 0.5), 'before you started'),
    };
    return Semantics(
      label: '$name: $words',
      child: ExcludeSemantics(
        child: Column(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle, border: Border.all(color: edge, width: 2)),
            ),
            const SizedBox(height: 4),
            Text(letter, style: TextStyle(color: p.muted, fontSize: 12)),
          ],
        ),
      ),
    );
  }
}

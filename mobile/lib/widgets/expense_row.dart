import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'meter.dart';
import 'type_style.dart';

/// One expense: type icon, description, category and date, amount.
class ExpenseRow extends StatelessWidget {
  const ExpenseRow({
    super.key,
    required this.expense,
    required this.categoryName,
    this.categoryEmoji,
    this.onTap,
    this.showDate = true,
  });

  final Expense expense;
  final String categoryName;

  /// The category's own emoji, shown in place of the type icon.
  final String? categoryEmoji;
  final VoidCallback? onTap;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final style = typeStyle(context, expense.type);
    final large = largeText(context);
    final amount = Text(formatPaise(expense.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700));
    final split = expense.sharedPaise > 0 ? ' · your share of ${formatPaiseShort(expense.amountPaise + expense.sharedPaise)}' : '';
    final subtitle = '${showDate ? '$categoryName · ${formatDate(expense.expenseDate)}' : categoryName}$split';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            if (categoryEmoji case final emoji?)
              EmojiBadge(emoji: emoji, background: style.soft)
            else
              TypeBadge(background: style.soft, foreground: style.text, icon: style.icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(expense.description, maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(subtitle, maxLines: large ? 2 : 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 13)),
                  // Large text: the amount goes under the name instead of beside it.
                  if (large) amount,
                ],
              ),
            ),
            if (!large) ...[const SizedBox(width: 8), amount],
          ],
        ),
      ),
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../data/models.dart';
import 'meter.dart';
import 'type_style.dart';

/// One expense: type icon, description, category and date, amount.
class ExpenseRow extends StatelessWidget {
  const ExpenseRow({super.key, required this.expense, required this.categoryName, this.onTap, this.showDate = true});

  final Expense expense;
  final String categoryName;
  final VoidCallback? onTap;
  final bool showDate;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final style = typeStyle(context, expense.type);
    final subtitle = showDate ? '$categoryName · ${formatDate(expense.expenseDate)}' : categoryName;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            TypeBadge(background: style.soft, foreground: style.text, icon: style.icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(expense.description, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600)),
                  Text(subtitle, maxLines: 1, overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.muted, fontSize: 13)),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(formatPaise(expense.amountPaise), style: const TextStyle(fontWeight: FontWeight.w700)),
          ],
        ),
      ),
    );
  }
}

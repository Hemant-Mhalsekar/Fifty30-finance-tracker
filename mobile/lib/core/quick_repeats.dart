import '../data/models.dart';

/// An expense logged again and again (same description, category, type and amount): a one-tap
/// "Log again" chip on Add expense.
class QuickRepeat {
  const QuickRepeat({required this.category, required this.description, required this.amountPaise, this.type});

  final Category category;
  final String description;
  final int amountPaise;

  /// Only for a category without a type (Other).
  final BudgetType? type;

  NewExpense expenseOn(String date) => NewExpense(
        amountPaise: amountPaise,
        categoryId: category.id,
        description: description,
        expenseDate: date,
        type: type,
      );
}

/// From the newest expenses (newest first), the combinations seen at least twice, most often
/// first, then most recent. Archived or unknown categories are left out: they cannot be logged.
List<QuickRepeat> quickRepeats(List<Expense> recent, List<Category> categories, {int limit = 6}) {
  final byId = {for (final c in categories.where((c) => !c.archived)) c.id: c};
  final found = <String, ({QuickRepeat repeat, int newest})>{};
  final counts = <String, int>{};
  for (var position = 0; position < recent.length; position++) {
    final e = recent[position];
    final category = byId[e.categoryId];
    final description = e.description.trim();
    if (category == null || description.isEmpty) continue;
    final key = [description.toLowerCase(), e.categoryId, e.type.apiName, e.amountPaise].join('|');
    counts[key] = (counts[key] ?? 0) + 1;
    found.putIfAbsent(
      key,
      () => (
        repeat: QuickRepeat(
          category: category,
          description: description,
          amountPaise: e.amountPaise,
          type: category.type == null ? e.type : null,
        ),
        newest: position,
      ),
    );
  }
  final keys = counts.keys.where((k) => counts[k]! >= 2).toList()
    ..sort((a, b) {
      final byCount = counts[b]!.compareTo(counts[a]!);
      return byCount != 0 ? byCount : found[a]!.newest.compareTo(found[b]!.newest);
    });
  return [for (final k in keys.take(limit)) found[k]!.repeat];
}

/// Category chips ordered by how recently each was used, then by name.
List<Category> orderByRecentUse(List<Category> categories, List<Expense> recent) {
  final rank = <String, int>{};
  for (var i = 0; i < recent.length; i++) {
    rank.putIfAbsent(recent[i].categoryId, () => i);
  }
  final usable = categories.where((c) => !c.archived).toList()
    ..sort((a, b) {
      final ra = rank[a.id];
      final rb = rank[b.id];
      if (ra != null && rb != null) return ra.compareTo(rb);
      if (ra != null) return -1;
      if (rb != null) return 1;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  return usable;
}

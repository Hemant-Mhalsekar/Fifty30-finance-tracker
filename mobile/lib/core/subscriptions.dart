import '../data/models.dart';

// The app's copy of the website's subscriptions.ts: the recurring payments that count as Wants.
// Rent, EMIs and SIPs are recurring too but are needs or savings, so they stay off the page.

const _perYear = {Frequency.weekly: 52, Frequency.monthly: 12, Frequency.yearly: 1};

class Subscription {
  const Subscription(this.item, this.category, this.yearlyPaise);

  final RecurringExpense item;
  final Category? category;
  final int yearlyPaise;
}

class Subscriptions {
  const Subscriptions(this.active, this.paused, this.yearlyPaise, this.monthlyPaise);

  /// Running ones, the costliest first.
  final List<Subscription> active;

  /// Shown, but not counted.
  final List<Subscription> paused;
  final int yearlyPaise;

  /// A twelfth of the year, in whole rupees.
  final int monthlyPaise;
}

int yearlyCost(RecurringExpense item) => item.amountPaise * _perYear[item.schedule.frequency]!;

Subscriptions subscriptions(List<RecurringExpense> items, List<Category> categories) {
  final byId = {for (final c in categories) c.id: c};
  final wants = [
    for (final item in items)
      if ((item.type ?? byId[item.categoryId]?.type) == BudgetType.want)
        Subscription(item, byId[item.categoryId], yearlyCost(item)),
  ]..sort((a, b) {
      final cost = b.yearlyPaise - a.yearlyPaise;
      return cost != 0 ? cost : a.item.description.compareTo(b.item.description);
    });
  final active = [for (final s in wants) if (!s.item.paused) s];
  final yearly = active.fold(0, (t, s) => t + s.yearlyPaise);
  return Subscriptions(active, [for (final s in wants) if (s.item.paused) s], yearly, (yearly / 1200).round() * 100);
}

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

/// The website's SubsFilter: everything, one frequency, or the paused ones.
enum SubsFilter { all, monthly, yearly, weekly, paused }

enum SubsSort { cost, next, name }

/// The rows a filter, a search and a sort leave; paused ones always after running ones.
List<Subscription> shownSubscriptions(Subscriptions data, SubsFilter filter, SubsSort sort, String search) {
  final words = search.trim().toLowerCase();
  final pool = switch (filter) {
    SubsFilter.paused => data.paused,
    SubsFilter.all => [...data.active, ...data.paused],
    _ => data.active,
  };
  final frequency = switch (filter) {
    SubsFilter.monthly => Frequency.monthly,
    SubsFilter.yearly => Frequency.yearly,
    SubsFilter.weekly => Frequency.weekly,
    _ => null,
  };
  final rows = [
    for (final s in pool)
      if ((frequency == null || s.item.schedule.frequency == frequency) &&
          (words.isEmpty ||
              s.item.description.toLowerCase().contains(words) ||
              (s.category?.name.toLowerCase().contains(words) ?? false)))
        s,
  ];
  int byName(Subscription a, Subscription b) => a.item.description.compareTo(b.item.description);
  rows.sort((a, b) {
    if (a.item.paused != b.item.paused) return a.item.paused ? 1 : -1;
    return switch (sort) {
      SubsSort.next => a.item.nextDueDate.compareTo(b.item.nextDueDate) != 0
          ? a.item.nextDueDate.compareTo(b.item.nextDueDate)
          : byName(a, b),
      SubsSort.name => byName(a, b),
      SubsSort.cost => b.yearlyPaise != a.yearlyPaise ? b.yearlyPaise - a.yearlyPaise : byName(a, b),
    };
  });
  return rows;
}

/// How many each filter would show, for the chips.
Map<SubsFilter, int> filterCounts(Subscriptions data) {
  int count(Frequency f) => data.active.where((s) => s.item.schedule.frequency == f).length;
  return {
    SubsFilter.all: data.active.length + data.paused.length,
    SubsFilter.monthly: count(Frequency.monthly),
    SubsFilter.yearly: count(Frequency.yearly),
    SubsFilter.weekly: count(Frequency.weekly),
    SubsFilter.paused: data.paused.length,
  };
}

/// Running ones due from [today] to [until], soonest first.
List<Subscription> comingUp(Subscriptions data, String today, String until) => [
      for (final s in data.active)
        if (s.item.nextDueDate.compareTo(today) >= 0 && s.item.nextDueDate.compareTo(until) <= 0) s,
    ]..sort((a, b) => a.item.nextDueDate.compareTo(b.item.nextDueDate));

/// Yearly cost by category, biggest first.
List<({String name, int yearlyPaise, int count})> byCategory(Subscriptions data) {
  final totals = <String, ({String name, int yearlyPaise, int count})>{};
  for (final s in data.active) {
    final name = s.category?.name ?? 'Other';
    final row = totals[name] ?? (name: name, yearlyPaise: 0, count: 0);
    totals[name] = (name: name, yearlyPaise: row.yearlyPaise + s.yearlyPaise, count: row.count + 1);
  }
  return totals.values.toList()..sort((a, b) => b.yearlyPaise - a.yearlyPaise);
}

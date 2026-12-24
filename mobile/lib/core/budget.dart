import '../data/models.dart';
import 'money.dart';

enum Tone { good, warn, bad }

/// What you can spend per day on needs and wants for the rest of the cycle, today included,
/// in whole rupees rounded down, so following it never overspends. 0 when nothing is left.
int dailyAllowancePaise(CycleReport report) {
  final left = report.needs.remainingPaise + report.wants.remainingPaise;
  final daysLeft = report.daysRemaining + 1;
  if (left <= 0) return 0;
  return left ~/ daysLeft ~/ 100 * 100;
}

/// The same pace pill as the website: over plan, ahead of an even pace by more than 5%, on track.
({String label, Tone tone}) paceStatus(CycleReport report) {
  if (report.needs.overspent || report.wants.overspent) return (label: 'Over plan', tone: Tone.bad);
  final budget = report.needs.allocatedPaise + report.wants.allocatedPaise;
  final spent = report.needs.spentPaise + report.wants.spentPaise;
  final pace = report.daysTotal > 0 ? budget * report.daysElapsed / report.daysTotal : budget.toDouble();
  if (spent > pace * 1.05) return (label: 'Ahead of pace', tone: Tone.warn);
  return (label: 'On track', tone: Tone.good);
}

enum AlertLevel { near, reached }

/// 'near' from exactly 80% of a bucket's plan, 'reached' from 100%. Integer maths, like the server.
AlertLevel? alertLevel(int spentPaise, int allocatedPaise) {
  if (allocatedPaise <= 0) return spentPaise > 0 ? AlertLevel.reached : null;
  if (spentPaise >= allocatedPaise) return AlertLevel.reached;
  if (spentPaise * 100 >= allocatedPaise * 80) return AlertLevel.near;
  return null;
}

/// Whole percent of a part, for labels; 0 without a whole.
int percentOf(int part, int whole) => whole > 0 ? (part * 100 / whole).round() : 0;

/// A category at 80% or more of its own limit per pay cycle ("Dining ₹3,000").
class CategoryAlert {
  const CategoryAlert(this.category, this.level, this.spentPaise);

  final Category category;
  final AlertLevel level;
  final int spentPaise;

  int get limitPaise => category.limitPaise!;
  int get percent => spentPaise * 100 ~/ limitPaise;
  bool get over => spentPaise > limitPaise;
}

/// What a category has had this cycle; Other can show up once per type, so its rows add up.
int categorySpent(CycleReport report, String categoryId) =>
    report.categories.where((c) => c.categoryId == categoryId).fold(0, (t, c) => t + c.spentPaise);

/// The website's categoryAlerts: categories at 80% or more of their limit, the fullest first.
List<CategoryAlert> categoryAlerts(CycleReport report, List<Category> categories) {
  final alerts = <CategoryAlert>[
    for (final c in categories)
      if (c.limitPaise != null && !c.archived)
        if (alertLevel(categorySpent(report, c.id), c.limitPaise!) case final level?)
          CategoryAlert(c, level, categorySpent(report, c.id)),
  ];
  alerts.sort((a, b) {
    final byPercent = b.percent - a.percent;
    return byPercent != 0 ? byPercent : a.category.name.compareTo(b.category.name);
  });
  return alerts;
}

/// One line for Home, like the website's categoryAlertText. daysLeft counts today.
String categoryAlertText(CategoryAlert a, int daysLeft) {
  final days = '$daysLeft ${daysLeft == 1 ? 'day' : 'days'}';
  final name = a.category.name;
  final limit = formatPaiseShort(a.limitPaise);
  if (a.over) return '$name is ${formatPaiseShort(a.spentPaise - a.limitPaise)} over its $limit limit.';
  if (a.level == AlertLevel.reached) return '$name: the whole $limit limit is used, with $days to go.';
  return '$name: ${a.percent}% of its $limit limit used, with $days to go.';
}

import '../data/models.dart';

/// The shared CSV's name, the same one the website downloads: "fifty30-expenses.csv" for all time,
/// otherwise "fifty30-expenses-2026-12-01-to-2026-12-31.csv" (an open start is "start", an open end
/// is today).
String csvFileName(ExpenseFilter filter, String today) {
  if (filter.from == null && filter.to == null) return 'fifty30-expenses.csv';
  return 'fifty30-expenses-${filter.from ?? 'start'}-to-${filter.to ?? today}.csv';
}

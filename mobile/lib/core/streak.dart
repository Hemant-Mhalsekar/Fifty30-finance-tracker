import '../data/models.dart';
import 'dates.dart';

// The app's copy of the website's streak.ts: a no-spend day is a day with nothing spent on
// Wants. Needs (rent, groceries) and investments don't break it. Keep the two in step.

enum DayState { clear, spent, future, before }

class NoSpendStreak {
  const NoSpendStreak({
    required this.days,
    required this.atLeast,
    required this.brokenToday,
    required this.week,
    required this.clearThisWeek,
  });

  /// Wants-free days in a row up to today (today counts while nothing is spent on wants).
  final int days;

  /// True when the run goes back to the start of the data, so it may be longer.
  final bool atLeast;

  /// Something was spent on wants today, so the run starts again tomorrow.
  final bool brokenToday;

  /// This week, Monday to Sunday.
  final List<({String date, DayState state})> week;
  final int clearThisWeek;
}

/// Null until something has been logged, so a new account isn't told it has a streak.
NoSpendStreak? noSpendStreak(WeeklyData data, String today) {
  final spentOn = <String>{};
  String? first;
  for (final d in data.daily) {
    if (d.spentPaise <= 0) continue;
    if (first == null || d.date.compareTo(first) < 0) first = d.date;
    if (d.type == BudgetType.want) spentOn.add(d.date);
  }
  if (first == null) return null;

  final brokenToday = spentOn.contains(today);
  var days = 0;
  var day = today;
  while (!brokenToday && day.compareTo(first) >= 0 && !spentOn.contains(day)) {
    days++;
    day = addDays(day, -1);
  }
  final atLeast = days > 0 && day.compareTo(first) < 0 && first.compareTo(data.from) <= 0;

  final monday = addDays(today, -(parseIsoDate(today).weekday - 1));
  DayState stateOf(String date) => date.compareTo(today) > 0
      ? DayState.future
      : date.compareTo(first!) < 0
          ? DayState.before
          : spentOn.contains(date)
              ? DayState.spent
              : DayState.clear;
  final week = [
    for (var i = 0; i < 7; i++) (date: addDays(monday, i), state: stateOf(addDays(monday, i))),
  ];
  return NoSpendStreak(
    days: days,
    atLeast: atLeast,
    brokenToday: brokenToday,
    week: week,
    clearThisWeek: week.where((d) => d.state == DayState.clear).length,
  );
}

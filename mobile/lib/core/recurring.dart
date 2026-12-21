import '../data/models.dart';

const weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const months = [
  'January', 'February', 'March', 'April', 'May', 'June',
  'July', 'August', 'September', 'October', 'November', 'December',
];

/// 1st, 2nd, 3rd, 4th … 11th, 12th, 13th … 21st, 22nd, 31st.
String ordinal(int day) {
  final lastTwo = day % 100;
  if (lastTwo >= 11 && lastTwo <= 13) return '${day}th';
  return switch (day % 10) {
    1 => '${day}st',
    2 => '${day}nd',
    3 => '${day}rd',
    _ => '${day}th',
  };
}

/// Most days a month can have; 29 for February, which is due on the 28th in other years.
int daysInMonth(int month) => const [31, 29, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month - 1];

/// "Every Saturday", "Every month on the 5th", "Every year on 15 March". The full label also says
/// where a day that some months or years lack falls; brief leaves that out, for one-line lists.
String scheduleLabel(Schedule s, {bool brief = false}) {
  if (s.frequency == Frequency.weekly) return 'Every ${weekdays[(s.dayOfWeek ?? 1) - 1]}';
  final day = s.dayOfMonth ?? 1;
  if (s.frequency == Frequency.yearly) {
    final base = 'Every year on $day ${months[(s.monthOfYear ?? 1) - 1]}';
    return s.monthOfYear == 2 && day == 29 && !brief ? '$base (28 February in other years)' : base;
  }
  final base = 'Every month on the ${ordinal(day)}';
  return day >= 29 && !brief ? '$base (or the last day of shorter months)' : base;
}

/// A new rule's schedule starts on today's weekday, day or date (in India).
Schedule defaultSchedule(Frequency frequency, String todayIso) {
  final d = DateTime.parse(todayIso);
  return switch (frequency) {
    Frequency.weekly => Schedule(frequency: frequency, dayOfWeek: d.weekday),
    Frequency.monthly => Schedule(frequency: frequency, dayOfMonth: d.day),
    Frequency.yearly => Schedule(frequency: frequency, monthOfYear: d.month, dayOfMonth: d.day),
  };
}

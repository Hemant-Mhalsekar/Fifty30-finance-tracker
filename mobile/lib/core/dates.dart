// The app is India-only, like the server: "today" is the date in IST (UTC+5:30, no daylight saving).

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// "Jan" for 1 … "Dec" for 12.
String monthName(int month) => _months[month - 1];

DateTime _istNow([DateTime? now]) => (now ?? DateTime.now()).toUtc().add(const Duration(hours: 5, minutes: 30));

/// Today's date in India as YYYY-MM-DD.
String todayIst([DateTime? now]) {
  final t = _istNow(now);
  return isoDate(DateTime.utc(t.year, t.month, t.day));
}

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime parseIsoDate(String iso) =>
    DateTime.utc(int.parse(iso.substring(0, 4)), int.parse(iso.substring(5, 7)), int.parse(iso.substring(8, 10)));

/// "2026-12-14" -> "14 Dec 2026".
String formatDate(String iso) {
  final d = parseIsoDate(iso);
  return '${d.day} ${_months[d.month - 1]} ${d.year}';
}

/// "Good morning" from 5:00, "Good afternoon" from 12:00, "Good evening" from 17:00 (IST).
String greeting([DateTime? now]) {
  final hour = _istNow(now).hour;
  if (hour >= 5 && hour < 12) return 'Good morning';
  if (hour >= 12 && hour < 17) return 'Good afternoon';
  return 'Good evening';
}

/// First word of the name for the greeting; null without a name.
String? firstName(String? name) {
  final trimmed = name?.trim() ?? '';
  if (trimmed.isEmpty) return null;
  return trimmed.split(RegExp(r'\s+')).first;
}

/// The date [days] after (or before, when negative) a YYYY-MM-DD date.
String addDays(String iso, int days) => isoDate(parseIsoDate(iso).add(Duration(days: days)));

/// "1 Dec – 31 Dec 2026", "28 Dec 2026 – 27 Jan 2027": a pay cycle's dates, like the website.
String formatRange(String fromIso, String toIso) {
  final from = parseIsoDate(fromIso);
  final start = fromIso.substring(0, 4) == toIso.substring(0, 4) ? '${from.day} ${_months[from.month - 1]}' : formatDate(fromIso);
  return '$start – ${formatDate(toIso)}';
}

/// "28 Dec": a short label for a chart column.
String shortDate(String iso) {
  final d = parseIsoDate(iso);
  return '${d.day} ${_months[d.month - 1]}';
}

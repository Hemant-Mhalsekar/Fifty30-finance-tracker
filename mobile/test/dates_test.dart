import 'package:fifty30/core/dates.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('today and the greeting follow India time', () {
    // 20:00 UTC is 01:30 the next day in India.
    final late = DateTime.utc(2026, 12, 14, 20, 0);
    expect(todayIst(late), '2026-12-15');
    expect(greeting(late), 'Good evening');
    expect(greeting(DateTime.utc(2026, 12, 14, 3, 0)), 'Good morning'); // 08:30 IST
    expect(greeting(DateTime.utc(2026, 12, 14, 8, 0)), 'Good afternoon'); // 13:30 IST
  });

  test('formats dates and first names', () {
    expect(formatDate('2026-12-14'), '14 Dec 2026');
    expect(firstName('  Asha  Rao '), 'Asha');
    expect(firstName('   '), isNull);
    expect(firstName(null), isNull);
  });
}

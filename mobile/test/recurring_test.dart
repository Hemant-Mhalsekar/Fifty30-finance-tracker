import 'package:fifty30/core/recurring.dart';
import 'package:fifty30/data/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('schedule labels, like the website', () {
    expect(scheduleLabel(const Schedule(frequency: Frequency.weekly, dayOfWeek: 6)), 'Every Saturday');
    expect(scheduleLabel(const Schedule(frequency: Frequency.monthly, dayOfMonth: 5)), 'Every month on the 5th');
    expect(scheduleLabel(const Schedule(frequency: Frequency.monthly, dayOfMonth: 31)),
        'Every month on the 31st (or the last day of shorter months)');
    expect(scheduleLabel(const Schedule(frequency: Frequency.monthly, dayOfMonth: 31), brief: true),
        'Every month on the 31st');
    expect(scheduleLabel(const Schedule(frequency: Frequency.yearly, monthOfYear: 2, dayOfMonth: 29)),
        'Every year on 29 February (28 February in other years)');
    expect([1, 2, 3, 4, 11, 12, 13, 21, 22, 23].map(ordinal).join(' '), '1st 2nd 3rd 4th 11th 12th 13th 21st 22nd 23rd');
  });

  test('a new rule starts on today and sends only the fields of its frequency', () {
    final weekly = defaultSchedule(Frequency.weekly, '2026-12-21'); // a Monday
    expect(weekly.toJson(), {'frequency': 'WEEKLY', 'dayOfWeek': 1});
    expect(defaultSchedule(Frequency.yearly, '2026-12-21').toJson(),
        {'frequency': 'YEARLY', 'dayOfMonth': 21, 'monthOfYear': 12});
    final input = RecurringInput(
      categoryId: 'c1',
      amountPaise: 1500000,
      description: 'Rent',
      schedule: defaultSchedule(Frequency.monthly, '2026-12-05'),
    );
    expect(input.toJson(paused: true), {
      'categoryId': 'c1',
      'amountPaise': 1500000,
      'description': 'Rent',
      'frequency': 'MONTHLY',
      'dayOfMonth': 5,
      'paused': true,
    });
    expect(daysInMonth(2), 29);
    // Older rules without a frequency are monthly, as on the server.
    expect(Frequency.parse(null), Frequency.monthly);
  });
}

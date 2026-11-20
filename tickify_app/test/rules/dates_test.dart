import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/common/dates.dart';

/// Dates as the app spells them.
void main() {
  test('a date-time shows its date and time as written; a plain date, the date alone', () {
    expect(dateTimeText('2026-11-19T14:32:05-05:00'), 'Nov 19, 2026, 14:32');
    expect(dateTimeText('2026-11-19T09:05:00Z'), 'Nov 19, 2026, 09:05'); // no conversion between zones
    expect(dateTimeText('2026-11-10'), 'Nov 10, 2026'); // never a made-up time
    expect(dateTimeText(' 2026-01-02 '), 'Jan 2, 2026');
  });

  test('a Log line\'s date and time, kept apart, read the same; without a time, the date', () {
    expect(dateTimeText('2026-11-19', time: '14:32'), 'Nov 19, 2026, 14:32');
    expect(dateTimeText('2026-11-19 14:32'), 'Nov 19, 2026, 14:32');
    expect(dateTimeText('2026-11-19', time: null), 'Nov 19, 2026');
  });

  test('what is not a date is shown as it is; nothing for nothing', () {
    expect(dateTimeText('someday'), 'someday');
    expect(dateTimeText('2026-13-40'), '2026-13-40');
    expect(dateTimeText(null), isNull);
  });

  test('a date-time is the day it says, whatever its offset: late in the evening is not tomorrow', () {
    final d = parseDate('2026-11-19T23:40:00-05:00')!; // already the 20th in UTC
    expect((d.year, d.month, d.day, d.hour), (2026, 11, 19, 23));
    expect(shortDate(d, DateTime(2026, 11, 20)), 'Nov 19');
    expect(parseDate('2026-11-19')!.day, 19);
    expect(parseDate('not a date'), isNull);
  });
}

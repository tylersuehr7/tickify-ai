import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Recurring issues (F-38): the schedule grammar, which day is due, and the goldens of the edit that makes one.
void main() {
  editGoldens('recurring');

  group('schedules read in plain words', () {
    test('every form, any case; nonsense does not read', () {
      expect(parseCadence('daily')?.describe(), 'Daily');
      expect(parseCadence('Weekdays')?.describe(), 'Weekdays');
      expect(parseCadence('every 3 days')?.describe(), 'Every 3 days');
      expect(parseCadence('weekly on Mon')?.describe(), 'Weekly on Monday');
      expect(parseCadence('weekly on tuesday, Thu')?.describe(), 'Weekly on Tuesday, Thursday');
      expect(parseCadence('every 2 weeks on Fri')?.describe(), 'Every 2 weeks on Friday');
      expect(parseCadence('monthly on the 1st')?.describe(), 'Monthly on the 1st');
      expect(parseCadence('monthly on the last day')?.describe(), 'Monthly on the last day');
      expect(parseCadence('every 3 months on the 15th')?.describe(), 'Every 3 months on the 15th');
      for (final bad in ['', 'weekly', 'weekly on Funday', 'every 0 days', 'monthly on the 32nd', 'hourly', 'mo']) {
        expect(parseCadence(bad), isNull, reason: bad);
      }
    });

    test('which days match', () {
      final anchor = DateTime(2026, 11, 2); // a Monday
      bool on(String c, DateTime d) => parseCadence(c)!.matches(d, anchor);
      expect(on('weekdays', DateTime(2026, 11, 13)), isTrue); // Friday
      expect(on('weekdays', DateTime(2026, 11, 14)), isFalse); // Saturday
      expect(on('every 2 weeks on Mon', DateTime(2026, 11, 16)), isTrue);
      expect(on('every 2 weeks on Mon', DateTime(2026, 11, 9)), isFalse);
      expect(on('every 3 days', DateTime(2026, 11, 8)), isTrue);
      expect(on('monthly on the 31st', DateTime(2026, 11, 30)), isTrue); // November's last day
      expect(on('monthly on the last', DateTime(2027, 2, 28)), isTrue);
      expect(on('every 2 months on the 1st', DateTime(2026, 12, 1)), isFalse);
      expect(on('every 2 months on the 1st', DateTime(2027, 1, 1)), isTrue);
    });
  });

  group('what is due', () {
    late Map<String, String> files;
    setUpAll(() async {
      final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v1');
      files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    });
    Workspace ws(String template) => buildWorkspace({...files, 'Orbit/Templates/Recurring/Weekly review.md': template});
    RecurringIssue only(Workspace w) => recurringIssues(w).single;

    test('the latest day on or before today, after the last one made; missed days make one issue', () {
      final r = only(ws('---\nrecurs: weekly on Mon\ncreated: 2026-10-01\n---\n\n# Weekly review\n'));
      expect((r.teamKey, r.title, r.project), ('ORB', 'Weekly review', null));
      expect(isoDay(dueDay(r, DateTime(2026, 11, 12))!), '2026-11-09'); // Thursday: Monday's is due
      expect(isoDay(nextDay(r, DateTime(2026, 11, 12))!), '2026-11-16');
      final made = only(ws('---\nrecurs: weekly on Mon\ncreated: 2026-10-01\nlast_created: 2026-11-09\n---\n'));
      expect(dueDay(made, DateTime(2026, 11, 12)), isNull);
      expect(isoDay(dueDay(made, DateTime(2026, 11, 30))!), '2026-11-30'); // three weeks missed: one, for the latest
    });

    test('nothing before it starts; nothing from a schedule that does not read', () {
      final later = only(ws('---\nrecurs: daily\nstarts: 2026-12-01\n---\n'));
      expect(dueDay(later, DateTime(2026, 11, 12)), isNull);
      expect(isoDay(nextDay(later, DateTime(2026, 11, 12))!), '2026-12-01');
      final bad = only(ws('---\nrecurs: whenever\n---\n'));
      expect(bad.cadence, isNull);
      expect(dueDay(bad, DateTime(2026, 11, 12)), isNull);
      expect(dueRecurring(ws('---\nrecurs: whenever\n---\n'), DateTime(2026, 11, 12)), isEmpty);
    });

    test('lint: a schedule that does not read, a missing one, a project not of the team', () {
      List<String> codes(String t) => [
        for (final p in lint(ws(t), now: DateTime(2026, 11, 12)))
          if (p.path.contains('Recurring')) p.code,
      ];
      expect(codes('---\nrecurs: weekly on Mon\n---\n'), isEmpty);
      expect(codes('---\nrecurs: whenever\n---\n'), ['recurs-invalid']);
      expect(codes('---\ntitle: x\n---\n'), ['recurs-missing']);
      expect(codes('---\nrecurs: daily\nproject: P-HAR-001\n---\n'), ['project-unknown']);
    });

    test('a template\'s own keys stay with it; the rest are the issue\'s', () {
      final r = only(
        ws('---\nrecurs: daily\ntitle: Standup\npriority: 1\nlabels: [core]\nlast_created: 2026-11-01\n---\n'),
      );
      expect(r.title, 'Standup');
      expect(r.fields, {
        'priority': 1,
        'labels': ['core'],
      });
    });
  });
}

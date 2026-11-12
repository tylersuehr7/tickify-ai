import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

void main() {
  editGoldens('edits');
  editGoldens('moves');

  test('Clock writes dates and timestamps in its offset', () {
    final c = Clock.fixed(DateTime.parse('2026-11-12T03:30:00Z'), offset: const Duration(hours: -5));
    expect((c.today(), c.isoNow()), ('2026-11-11', '2026-11-11T22:30:00-05:00'));
    final ist = Clock.fixed(DateTime.parse('2026-11-12T20:00:00Z'), offset: const Duration(hours: 5, minutes: 30));
    expect(ist.isoNow(), '2026-11-13T01:30:00+05:30');
  });
}

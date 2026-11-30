import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

void main() {
  group('withoutExitCriteria (F-26)', () {
    test('a note without the section is returned as it is', () {
      const text = '# A\n\n## Goal\nShip.\n\n## Log\n- 2026-11-04: created.\n';
      expect(withoutExitCriteria(text), text);
    });

    test('criteria that only link to the epic\'s issues go; the section goes with them', () {
      const text =
          '# A\n\n## Goal\nShip.\n\n## Exit criteria\n- [x] [[T-002]] (High)\n- [ ] [[T-003|the other]]\n\n'
          '## Issues\n1. [[T-002]]\n\n## Log\n- 2026-11-04: created.\n';
      expect(
        withoutExitCriteria(text, children: {'T-003'}),
        '# A\n\n## Goal\nShip.\n\n## Issues\n1. [[T-002]]\n\n## Log\n- 2026-11-04: created.\n',
      );
    });

    test('what else it said is kept as plain lines at the end of the Goal', () {
      const text =
          '# A\n\n## Goal\nShip.\n\n## Exit criteria\n- [x] [[T-002]]\n- [ ] Goldens match.\n  On both machines.\n'
          '- [x] [[T-009]] is merged\nA note.\n\n## Issues\n1. [[T-002]]\n';
      expect(
        withoutExitCriteria(text),
        '# A\n\n## Goal\nShip.\n\n- Goldens match.\n  On both machines.\n- [[T-009]] is merged\nA note.\n\n'
        '## Issues\n1. [[T-002]]\n',
      );
    });

    test('with no Goal: the Description takes them, else a Goal where the section was', () {
      expect(
        withoutExitCriteria('# A\n\n## Description\n\n## Exit criteria\n- [ ] One.\n\n## Log\n'),
        '# A\n\n## Description\n- One.\n\n## Log\n',
      );
      expect(
        withoutExitCriteria('# A\n\n## Exit criteria\n- [ ] One.\n\n## Log\n- x\n'),
        '# A\n\n## Goal\n- One.\n\n## Log\n- x\n',
      );
      expect(withoutExitCriteria('# A\n\n## Exit criteria\n- [ ] One.\n'), '# A\n\n## Goal\n- One.\n');
    });

    test('the last section: no blank lines left hanging; fences and CRLF are respected', () {
      expect(
        withoutExitCriteria('# A\n\n## Goal\nShip.\n\n## Exit criteria\n- [ ] [[T-2]]\n', children: {'T-2'}),
        '# A\n\n## Goal\nShip.\n',
      );
      const fenced = '# A\n\n```\n## Exit criteria\n- [ ] not one\n```\n';
      expect(withoutExitCriteria(fenced), fenced);
      expect(
        withoutExitCriteria('# A\r\n\r\n## Goal\r\nShip.\r\n\r\n## Exit criteria\r\n- [ ] One.\r\n\r\n## Log\r\n'),
        '# A\r\n\r\n## Goal\r\nShip.\r\n\r\n- One.\r\n\r\n## Log\r\n',
      );
    });
  });
}

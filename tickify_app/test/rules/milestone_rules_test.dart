import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/projects/milestone_rules.dart';

const _body = '''

# M1 Writers

**Project:** [[Pods/ORB/Projects/P-ORB-001/README|P-ORB-001]]

## Description
The writers milestone.

## Additional notes
Written at the end.
''';

const _older = '''

# M1 Writers

## Goal
Ship the writers.

## Exit criteria
- [ ] Every issue is Done.

## Summary
It went well.
''';

void main() {
  test('a section reads by its name; an older note\'s Goal and Summary are read as the new ones', () {
    expect(milestoneSection(_body, 'Description'), 'The writers milestone.');
    expect(milestoneSection(_body, 'Additional notes'), 'Written at the end.');
    expect(milestoneSection(_older, 'Description'), 'Ship the writers.');
    expect(milestoneSection(_older, 'Additional notes'), 'It went well.');
    expect(milestoneSection('# M1\n', 'Description'), '');
  });

  test('writing a section changes that section only', () {
    expect(
      withMilestoneSection(_body, 'Description', 'New text.\n\n- a list\n'),
      _body.replaceFirst('The writers milestone.', 'New text.\n\n- a list'),
    );
    expect(
      withMilestoneSection(_body, 'Additional notes', 'Done.'),
      _body.replaceFirst('Written at the end.', 'Done.'),
    );
    // Emptied: the heading stays, as a new milestone has it.
    expect(
      withMilestoneSection(_body, 'Description', '  '),
      _body.replaceFirst('## Description\nThe writers milestone.\n', '## Description\n'),
    );
    // Written back unchanged, the note is byte for byte what it was.
    expect(withMilestoneSection(_body, 'Description', milestoneSection(_body, 'Description')), _body);
    expect(withMilestoneSection(_body, 'Additional notes', milestoneSection(_body, 'Additional notes')), _body);
  });

  test('an older name is renamed as it is written; the other sections stay', () {
    expect(
      withMilestoneSection(_older, 'Description', 'Ship them.'),
      _older.replaceFirst('## Goal\nShip the writers.', '## Description\nShip them.'),
    );
    expect(
      withMilestoneSection(_older, 'Additional notes', 'Fine.'),
      _older.replaceFirst('## Summary\nIt went well.', '## Additional notes\nFine.'),
    );
  });

  test('a note without the section gets it: Description first, Additional notes last', () {
    const bare = '\n# M2 Readers\n\n## Additional notes\nLater.\n';
    expect(
      withMilestoneSection(bare, 'Description', 'Read things.'),
      '\n# M2 Readers\n\n## Description\nRead things.\n\n## Additional notes\nLater.\n',
    );
    expect(
      withMilestoneSection('\n# M2 Readers\n\n## Description\nRead things.\n\n\n', 'Additional notes', 'More.'),
      '\n# M2 Readers\n\n## Description\nRead things.\n\n## Additional notes\nMore.\n',
    );
    expect(
      withMilestoneSection('\n# M2 Readers\n', 'Description', 'Read.'),
      '\n# M2 Readers\n\n## Description\nRead.\n',
    );
  });

  test('a ## inside a code fence is not a heading', () {
    const fenced = '## Description\n```\n## not a heading\n```\n\n## Additional notes\nx\n';
    expect(milestoneSection(fenced, 'Description'), '```\n## not a heading\n```');
    expect(withMilestoneSection(fenced, 'Additional notes', 'y'), fenced.replaceFirst('\nx\n', '\ny\n'));
    expect(sectionTextProblem('```\n## fine\n```\n### also fine'), isNull);
    expect(sectionTextProblem('text\n## Not fine'), isNotNull);
    expect(sectionTextProblem('# Not fine'), isNotNull);
  });

  test('late: the target date has passed and the milestone is not closed', () {
    expect(milestoneOverdue('2026-11-01', 'In Progress', '2026-11-19'), isTrue);
    expect(milestoneOverdue('2026-11-01', 'Planned', '2026-11-19'), isTrue);
    expect(milestoneOverdue('2026-11-19', 'In Progress', '2026-11-19'), isFalse); // due today
    expect(milestoneOverdue('2026-11-01', 'Done', '2026-11-19'), isFalse);
    expect(milestoneOverdue('2026-11-01', 'Canceled', '2026-11-19'), isFalse);
    expect(milestoneOverdue(null, 'Planned', '2026-11-19'), isFalse);
  });
}

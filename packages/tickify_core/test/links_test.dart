import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

void main() {
  group('WikiLink.parse (F-29)', () {
    test('forms', () {
      final l = WikiLink.parse('[[A/Notes/Plan#Goals|the plan]]')!;
      expect((l.target, l.heading, l.alias, l.embed), ('A/Notes/Plan', 'Goals', 'the plan', false));
      final b = WikiLink.parse('[[Unique#^abc123]]')!;
      expect((b.target, b.block, b.heading), ('Unique', 'abc123', null));
      final e = WikiLink.parse('![[A/Board.base#M0]]')!;
      expect((e.target, e.heading, e.embed), ('A/Board.base', 'M0', true));
      expect(WikiLink.parse(r'[[A/README\|Engine]]')!.alias, 'Engine'); // escaped pipe in a table
      expect(WikiLink.parse('[[#Same note]]')!.target, '');
      expect(WikiLink.parse('not a link'), isNull);
      expect(WikiLink.parse('[[a]] trailing'), isNull);
    });
    test('linksIn skips inline and fenced code', () {
      final links = linksIn('see [[A]] and `[[B]]`\n```\n[[C]]\n```\n~~~\n[[D]]\n~~~\n![[E#x]] | [[F\\|f]]\n');
      expect(links.map((l) => l.target), ['A', 'E', 'F']);
    });
  });

  test('sanitizeTitle and link styles (F-11, F-31)', () {
    expect(
      sanitizeTitle('Body writer: sections/criteria #1 [draft]  ok?'),
      'Body writer- sections-criteria -1 -draft- ok-',
    );
    expect(issueLink('ORB-012', 'Body writer: sections'), '[[ORB-012 Body writer- sections]]');
    expect(
      pathLink('T/Projects/P-T-001 X/Milestones/M1 One.md', 'M1 One'),
      '[[T/Projects/P-T-001 X/Milestones/M1 One|M1 One]]',
    );
  });

  group('LinkResolver (F-30)', () {
    final r = LinkResolver(
      [
        'A/Notes/Plan.md',
        'B/Plan.md',
        'A/Unique.md',
        'A/Other.md',
        'B/Other2.md',
        'A/Projects/P-A-001 X/README.md',
        'B/README.md',
        'A/Projects/P-A-001 X/Board.base',
        'Case/Mixed Case.md',
      ],
      {
        'A/Unique.md': ['North Star'],
        'A/Other.md': ['Dup Alias'],
        'B/Other2.md': ['Dup Alias'],
      },
    );
    final cases = <String, String>{
      // step 1: exact path, with or without .md
      'A/Unique': 'Resolved(A/Unique.md)',
      'A/Unique.md': 'Resolved(A/Unique.md)',
      'A/Projects/P-A-001 X/README': 'Resolved(A/Projects/P-A-001 X/README.md)',
      'A/Projects/P-A-001 X/Board.base': 'Resolved(A/Projects/P-A-001 X/Board.base)',
      // step 2: the only path ending with it
      'Unique': 'Resolved(A/Unique.md)',
      'Notes/Plan': 'Resolved(A/Notes/Plan.md)',
      'P-A-001 X/README': 'Resolved(A/Projects/P-A-001 X/README.md)',
      // step 3: alias
      'North Star': 'Resolved(A/Unique.md, alias)',
      // step 4: case-insensitive, reported
      'unique': 'Resolved(A/Unique.md, case-insensitive)',
      'mixed case': 'Resolved(Case/Mixed Case.md, case-insensitive)',
      'north star': 'Resolved(A/Unique.md, alias, case-insensitive)',
      // step 5
      'Plan': 'Ambiguous([A/Notes/Plan.md, B/Plan.md])',
      'README': 'Ambiguous([A/Projects/P-A-001 X/README.md, B/README.md])',
      'Dup Alias': 'Ambiguous([A/Other.md, B/Other2.md])',
      'Missing': 'Unresolved',
      '': 'Unresolved',
    };
    cases.forEach((target, expected) {
      test('"$target"', () => expect('${r.resolve(target)}', expected));
    });
  });

  group('vault-v1', () {
    test('every link in every note resolves to exactly one file', () async {
      final fs = LocalFs('${Directory.current.path}/../../fixtures/vault-v1');
      final entries = await fs.list();
      final notes = [
        for (final e in entries)
          if (e.path.endsWith('.md')) parseNote(e.path, (await fs.read(e.path))!),
      ];
      final resolver = LinkResolver.fromNotes(notes, entries.map((e) => e.path).where((p) => !p.endsWith('.md')));
      final bad = <String>[];
      var count = 0;
      for (final n in notes.where((n) => n.kind != NoteKind.template)) {
        for (final l in linksIn(n.text)) {
          count++;
          final res = resolver.resolve(l.target);
          if (res is! Resolved || res.caseInsensitive) bad.add('${n.path}: $l → $res');
        }
      }
      expect(bad, isEmpty);
      expect(count, greaterThan(100));
      // The two alias cases from EXPECTED-vault-v1.md.
      expect('${resolver.resolve('North Star')}', 'Resolved(Orbit/Resources/Vision.md, alias)');
      expect(
        '${resolver.resolve('ORB-020')}',
        'Resolved(Harbor/Projects/P-HAR-001 Portal/Issues/HAR-009 Queue metrics.md, alias)',
      );
    });
  });
}

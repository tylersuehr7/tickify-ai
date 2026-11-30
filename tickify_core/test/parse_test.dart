import 'dart:io';
import 'dart:math';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

const issuePath = 'Pods/T/Projects/P-T-001/Issues/T-004.md';

String issue({String frontmatter = '', String body = ''}) =>
    '''---
id: T-004
title: "Parse body"
type: issue
status: Todo
milestone: M1
priority: 2
labels:
  - core
blocked_by:
  - "[[T-003 Parse frontmatter]]"
parent: "[[T-001 Epic]]"
waiting_on: []
${frontmatter}created: 2026-11-04
updated: 2026-11-10
---

# T-004 Parse body

**Milestone:** [[T/Projects/P-T-001 X/Milestones/M1 One|M1 One]] · **Priority:** High · **Parent:** [[T-001 Epic]]

$body## Acceptance criteria
- [ ] First.
- [x] Second.

## Log
- 2026-11-04: created.
- 2026-11-05 (agent, session t-m1-1): did things.
''';

void main() {
  group('kinds from location and type (F-1, F-3, F-5, F-6, F-8, F-27)', () {
    test('locations', () {
      expect(kindForPath('README.md'), NoteKind.workspaceReadme);
      expect(kindForPath('Pods/T/README.md'), NoteKind.podReadme);
      expect(kindForPath('Pods/T/Projects/P-T-001/README.md'), NoteKind.projectReadme);
      expect(kindForPath('Pods/T/Projects/P-T-001/Issues/T-001.md'), NoteKind.issue);
      expect(kindForPath('Pods/T/Issues/T-002.md'), NoteKind.issue);
      expect(kindForPath('Pods/T/Projects/P-T-001/Milestones/P-T-001-M1.md'), NoteKind.milestone);
      expect(kindForPath('.templates/Issue.md'), NoteKind.template);
      expect(kindForPath('.templates/Documents/Spec.md'), NoteKind.template);
      expect(kindForPath('Library/README.md'), NoteKind.document);
      expect(kindForPath('Pods/T/Library/Notes/Plan.md'), NoteKind.document);
      expect(kindForPath('Pods/T/Projects/P-T-001/Library/PRD.md'), NoteKind.document);
      // Markdown where the layout places none (F-3).
      expect(kindForPath('Pods/T/Projects/P-T-001/Notes.md'), NoteKind.other);
      expect(kindForPath('Pods/T/Issues/Sub/T-003.md'), NoteKind.other);
      expect(kindForPath('Stray.md'), NoteKind.other);
      expect(kindForPath('T/README.md'), NoteKind.other);
    });
    test('a README without the matching type is not one', () {
      expect(parseNote('README.md', '---\ntype: workspace\nformat: 2\n---\n').kind, NoteKind.workspaceReadme);
      expect(parseNote('README.md', '# Just a readme\n').kind, NoteKind.other);
      expect(parseNote('Pods/T/README.md', '---\ntype: project\n---\n').kind, NoteKind.other);
      expect(parseNote('Pods/T/README.md', '---\ntype: pod\n---\n').kind, NoteKind.podReadme);
    });
  });

  group('frontmatter (F-13, F-14, F-19)', () {
    test('fields keep values and line spans', () {
      final n = parseNote(issuePath, issue());
      expect(n.problems, isEmpty);
      expect(n.string('id'), 'T-004');
      expect(n.integer('priority'), 2);
      expect(n.list('labels'), ['core']);
      expect(n.list('blocked_by'), ['[[T-003 Parse frontmatter]]']);
      expect(n.list('waiting_on'), isEmpty);
      expect(n.string('created'), '2026-11-04'); // dates stay text (F-19)
      expect(n.fields['id']!.startLine, 1);
      expect((n.fields['labels']!.startLine, n.fields['labels']!.endLine), (7, 8));
      expect((n.fields['blocked_by']!.startLine, n.fields['blocked_by']!.endLine), (9, 10));
      expect(n.frontmatterEnd, 15);
    });
    test('flow lists and empty values read as lists (F-14)', () {
      final n = parseNote(issuePath, issue(frontmatter: 'reviewers: [a, b]\nextra:\n'));
      expect(n.list('reviewers'), ['a', 'b']);
      expect(n.list('extra'), isEmpty);
      expect(n.problems, isEmpty);
    });
    test('unquoted wikilinks are recovered and reported (F-14)', () {
      final n = parseNote(
        issuePath,
        issue()
            .replaceFirst('  - "[[T-003 Parse frontmatter]]"', '  - [[T-003 Parse frontmatter]]')
            .replaceFirst('parent: "[[T-001 Epic]]"', 'parent: [[T-001 Epic]]'),
      );
      expect(n.list('blocked_by'), ['[[T-003 Parse frontmatter]]']);
      expect(n.string('parent'), '[[T-001 Epic]]');
      expect(n.problems.map((p) => p.code), ['yaml-unquoted-link', 'yaml-unquoted-link']);
    });
    test('broken YAML is a problem, not an exception', () {
      final n = parseNote(issuePath, '---\nid: [unclosed\n---\n# T-004 X\n');
      expect(n.problems.single.code, 'yaml-invalid');
      expect(n.h1, 'T-004 X');
    });
    test('unterminated frontmatter and a non-map are problems', () {
      expect(parseNote(issuePath, '---\nid: T-1\n# no end\n').problems.single.code, 'frontmatter-unterminated');
      expect(parseNote(issuePath, '---\n- a\n- b\n---\n').problems.single.code, 'frontmatter-not-map');
    });
    test('type: ticket is kept as written; meaning is decided later (F-36)', () {
      expect(parseNote(issuePath, issue().replaceFirst('type: issue', 'type: ticket')).string('type'), 'ticket');
    });
  });

  group('body (F-20…F-26)', () {
    test('H1, header line, free prose, sections (F-20, F-21, F-22)', () {
      final n = parseNote(issuePath, issue(body: 'Free prose stays.\n\n## Why\nBecause.\n\n'));
      expect(n.h1, 'T-004 Parse body');
      expect(n.headerLine!.milestone, '[[T/Projects/P-T-001 X/Milestones/M1 One|M1 One]]');
      expect(n.headerLine!.priority, 'High');
      expect(n.headerLine!.parent, '[[T-001 Epic]]');
      expect(n.headerLine!.epic, isFalse);
      expect(n.sections.map((s) => s.name), ['Why', 'Acceptance criteria', 'Log']);
    });
    test('header line variants (F-21)', () {
      HeaderLine h(String line) => parseNote(issuePath, '# T-1 A\n\n$line\n').headerLine!;
      expect(h('**Milestone:** [[M1 A]] · **Priority:** Low · **Epic**').epic, isTrue);
      expect(h('**Milestone:** [[M1 A]] · **Priority:** Low').parent, isNull);
      final triage = h('**Priority:** Urgent');
      expect((triage.milestone, triage.priority), (null, 'Urgent'));
      expect(
        parseNote(issuePath, '# T-1 A\n\n**Priority:** Low · **Mood:** happy\n').problems.single.code,
        'header-line-part',
      );
    });
    test('criteria: top level only, [x] and [X], continuation lines (F-23)', () {
      final n = parseNote(
        issuePath,
        '# T-1 A\n\n## Acceptance criteria\n- [ ] One\n  more of one\n  - [ ] nested is continuation\n- [X] Two\n'
        'not a criterion\n\n## Exit criteria\n- [x] Three\n\n## Scope\n- [ ] not in a criteria section\n',
      );
      expect(n.criteria.map((c) => (c.checked, c.text, c.line, c.endLine, c.section)), [
        (false, 'One\nmore of one\n- [ ] nested is continuation', 3, 5, 'Acceptance criteria'),
        (true, 'Two', 6, 6, 'Acceptance criteria'),
      ]); // `## Exit criteria` holds none: an epic has no criteria (F-26)
    });
    test('Log lines by the F-24 grammar', () {
      final n = parseNote(
        issuePath,
        '# T-1 A\n\n## Log\n- 2026-11-04: created.\n- 2026-11-05 (Sam): looked.\n'
        '- 2026-11-06 (agent, session tai-m1-1): did it.\n- 2026-11-07 (codex, session x-9): too.\n- yesterday: no\n',
      );
      expect(n.log.map((l) => (l.date, l.author, l.session, l.text)), [
        ('2026-11-04', null, null, 'created.'),
        ('2026-11-05', 'Sam', null, 'looked.'),
        ('2026-11-06', 'agent', 'tai-m1-1', 'did it.'),
        ('2026-11-07', 'codex', 'x-9', 'too.'),
      ]);
      expect(n.problems.single.code, 'log-line-invalid');
      expect(n.problems.single.line, 7);
    });
    test('fenced code is opaque (F-25)', () {
      final n = parseNote(
        issuePath,
        '# T-1 A\n\n## Acceptance criteria\n```md\n## Log\n- [ ] fake\n```\n~~~\n- 2026-01-01: fake\n~~~\n- [ ] real\n',
      );
      expect(n.sections.map((s) => s.name), ['Acceptance criteria']);
      expect(n.criteria.single.text, 'real');
    });
    test('the epic list links are collected (F-26)', () {
      final n = parseNote(issuePath, '# T-1 A\n\n## Issues\n1. [[T-2]]\n2. [[T-3]]\n');
      expect((n.sections.single.name, n.sections.single.alias), ('Issues', false));
      expect(n.listLinks, ['[[T-2]]', '[[T-3]]']);
    });
  });

  group('templates and text shape (F-8, F-36)', () {
    test('template placeholders are not problems (F-8)', () {
      final n = parseNote('.templates/Issue.md', '---\nid: T-000\n---\n\n## Log\n- YYYY-MM-DD: created.\n');
      expect(n.kind, NoteKind.template);
      expect(n.problems, isEmpty);
    });
    test('CRLF and a missing final newline are detected and the text kept (F-36)', () {
      final crlf = issue().replaceAll('\n', '\r\n').trimRight();
      final n = parseNote(issuePath, crlf);
      expect((n.crlf, n.finalNewline, n.text == crlf), (true, false, true));
      expect(n.problems, isEmpty);
      expect(n.criteria.length, 2);
      expect(n.log.length, 2);
    });
  });

  group('vault-v2 fixtures', () {
    final root = '${Directory.current.path}/../fixtures/vault-v2';
    late final Map<String, String> texts;
    setUpAll(() async {
      final fs = LocalFs(root);
      texts = {
        for (final e in await fs.list())
          if (e.path.endsWith('.md')) e.path: (await fs.read(e.path))!,
      };
    });

    test('every fixture note parses with no problems', () {
      final problems = [for (final e in texts.entries) ...parseNote(e.key, e.value).problems];
      expect(problems, isEmpty);
      expect(texts.length, 44); // 42 notes, the issue template and the guide for agents
    });

    test('parseNote never throws: 1,000 mutations of every fixture note', () {
      final rnd = Random(42);
      const noise = '[[]]---\r\n`~#';
      var parsed = 0;
      for (final e in texts.entries) {
        final lines = e.value.split('\n');
        for (var k = 0; k < 1000; k++) {
          final m = List.of(lines);
          switch (rnd.nextInt(5)) {
            case 0:
              m.removeRange(rnd.nextInt(m.length), m.length); // truncate
            case 1:
              if (m.isNotEmpty) m.removeAt(rnd.nextInt(m.length)); // delete a line
            case 2:
              if (m.isNotEmpty) m.insert(rnd.nextInt(m.length), m[rnd.nextInt(m.length)]); // duplicate a line
            case 3:
              final i = rnd.nextInt(m.length);
              m[i] = String.fromCharCodes(List.generate(rnd.nextInt(40), (_) => rnd.nextInt(0x3000) + 1)); // garbage
            case 4:
              final s = m.join('\n');
              final cut = rnd.nextInt(s.length + 1);
              m
                ..clear()
                ..add(s.substring(0, cut) + noise[rnd.nextInt(noise.length)] + s.substring(cut));
          }
          parseNote(e.key, m.join('\n'));
          parsed++;
        }
      }
      expect(parsed, texts.length * 1000);
    });
  });

  group('body sections', () {
    test('a body splits at ## headings; fenced blocks are opaque', () {
      final s = splitSections('intro\n## Why\nbecause\n```\n## not a heading\n```\n## Scope\n- a\n');
      expect(s.map((x) => x.$1), [null, 'Why', 'Scope']);
      expect(s[1].$2, 'because\n```\n## not a heading\n```');
      expect(s[2].$2, '- a\n');
    });

    test('a criteria section without its criteria: the boxes and their continuations go, prose stays', () {
      expect(withoutCriteria('Note.\n- [ ] one\n  more of one\n- [x] two\nAfter.\n'), 'Note.\nAfter.\n');
    });

    test('withoutCriteria removes exactly what the parser reads as criteria, nothing more or less', () {
      const section =
          'Note.\n'
          '* [ ] a star box is not a criterion (F-23)\n'
          '  - [ ] nor is an indented one\n'
          '```\n- [ ] nor one in a code block\n```\n'
          '- [ ] a real one\n'
          ' continued with one space\n'
          'After.';
      final note = parseNote(issuePath, issue(body: '# Parse body\n\n## Acceptance criteria\n\n$section\n'));
      // Only the real one is read (First. and Second. come with the helper's issue).
      expect(note.criteria.map((c) => c.text), ['a real one\ncontinued with one space', 'First.', 'Second.']);
      expect(
        withoutCriteria(section),
        'Note.\n'
        '* [ ] a star box is not a criterion (F-23)\n'
        '  - [ ] nor is an indented one\n'
        '```\n- [ ] nor one in a code block\n```\n'
        'After.',
      );
    });
  });
}

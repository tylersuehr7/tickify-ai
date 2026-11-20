import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/issues/issue_rules.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Issue rules: where a new issue goes, template property kinds.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('where a new issue goes: the view\'s project and milestone, its pod\'s Triage, or the first project', () {
    expect(createDefaults(ws, const MilestoneTarget('P-ORB-001', 'M1')), (
      pod: 'ORB',
      project: 'P-ORB-001',
      milestone: 'M1',
    ));
    expect(createDefaults(ws, const ProjectTarget('P-ORB-001')), (pod: 'ORB', project: 'P-ORB-001', milestone: null));
    expect(createDefaults(ws, const TriageTarget('HAR')), (pod: 'HAR', project: null, milestone: null));
    final i = ws.issue('ORB-007')!;
    expect(createDefaults(ws, const IssueTarget('ORB-007')), (
      pod: 'ORB',
      project: i.projectId,
      milestone: i.milestone,
    ));
    final first = ws.projects.values.first;
    expect(createDefaults(ws, const SettingsTarget()), (pod: first.podKey, project: first.id, milestone: null));
  });

  test('a new issue from a view over every pod asks for its pod; from anywhere else a pod is implied', () {
    expect(createAsksForPod(const AllTriageTarget()), isTrue);
    expect(createAsksForPod(const AllIssuesTarget()), isTrue);
    for (final at in [const TriageTarget('ORB'), const PodIssuesTarget('ORB'), const WorkspaceTarget()]) {
      expect(createAsksForPod(at), isFalse, reason: '$at');
    }
  });

  test('a template property is edited by its kind, read from its value or the template\'s', () {
    final i = ws.issue('ORB-007')!;
    expect(propertyKind(ws, i, 'estimate'), isNot(PropertyKind.list)); // a scalar in the template
    expect(propertyKind(ws, i, 'labels'), PropertyKind.list);
    expect(propertyKind(ws, i, 'created'), PropertyKind.date);
    expect(propertyKind(ws, i, 'parent'), PropertyKind.link);
    expect(propertyKind(ws, i, 'priority'), PropertyKind.number);
    expect(propertyKind(ws, i, 'nothing_like_this'), PropertyKind.text);
  });

  test('a list\'s columns by width: labels give way first, then Criteria, then Milestone', () {
    expect(issueListColumns(1200), (labels: true, milestone: true, criteria: true));
    expect(issueListColumns(700), (labels: false, milestone: true, criteria: true));
    expect(issueListColumns(600), (labels: false, milestone: true, criteria: false));
    expect(issueListColumns(400), (labels: false, milestone: false, criteria: false));
  });

  group('sections', () {
    /// ORB-007 (Description, Scope, Notes, Acceptance criteria) with its text changed.
    Issue changed(String Function(String text) change, {String id = 'ORB-007'}) {
      final path = ws.issue(id)!.path;
      return buildWorkspace({for (final n in ws.notes.values) n.path: n.path == path ? change(n.text) : n.text})
          .issue(id)!;
    }

    String without(String text, String section) =>
        text.replaceFirst(RegExp('\n## $section\n[\\s\\S]*?(?=\n## Log)'), '');

    test('the sections an issue can still get: the optional ones it lacks, in their order; none for an epic', () {
      final i = ws.issue('ORB-007')!;
      expect(addableSections(i, criteria: true), ['Out of scope', 'Docs', 'Findings', 'Open questions']);
      final bare = changed((t) => without(t, 'Acceptance criteria').replaceFirst('## Scope\n- Lint.\n\n', ''));
      expect(addableSections(bare, criteria: true), optionalIssueSections);
      // Until the core can make the section, Acceptance criteria is not offered.
      expect(addableSections(bare), [
        for (final s in optionalIssueSections)
          if (criteriaSectionCanBeAdded || s != 'Acceptance criteria') s,
      ]);
      expect(addableSections(ws.issue('ORB-010')!), isEmpty); // an epic
      for (final s in optionalIssueSections) {
        expect(sectionHints[s], isNotNull, reason: s);
      }
    });

    test('the page\'s sections: the file\'s own, in its order; an old Why is the Description', () {
      List<String?> headings(Issue i, {String? adding}) => [for (final b in issueBlocks(i, adding: adding)) b.heading];
      final i = ws.issue('ORB-007')!;
      expect(headings(i), [null, 'Description', 'Scope', 'Notes', 'Acceptance criteria']);
      expect(issueBlocks(i).every((b) => b.inFile), isTrue);
      final old = changed((t) => t.replaceFirst('## Description', '## Why'));
      expect(headings(old), headings(i));
      expect(issueBlocks(old)[1].text.trim(), 'Lint is needed.');
      // With both, the Description is the Description and Why is prose of its own.
      final both = changed((t) => t.replaceFirst('## Scope', '## Why\nBecause.\n\n## Scope'));
      expect(headings(both), [null, 'Description', 'Why', 'Scope', 'Notes', 'Acceptance criteria']);
    });

    test('an issue with no Description gets an empty one first; an epic does not', () {
      final none = changed((t) => t.replaceFirst('## Description\nLint is needed.\n\n', ''));
      final blocks = issueBlocks(none);
      expect([for (final b in blocks) b.heading], [null, 'Description', 'Scope', 'Notes', 'Acceptance criteria']);
      expect(blocks[1], (heading: 'Description', text: '', inFile: false));
      expect(issueBlocks(ws.issue('ORB-010')!).any((b) => b.heading == 'Description'), isFalse);
    });

    test('a section being added is where the file will have it: after the last one that goes before it', () {
      List<String?> headings(String adding) => [
        for (final b in issueBlocks(ws.issue('ORB-007')!, adding: adding)) b.heading,
      ];
      expect(headings('Out of scope'), [null, 'Description', 'Scope', 'Out of scope', 'Notes', 'Acceptance criteria']);
      expect(headings('Findings'), [null, 'Description', 'Scope', 'Notes', 'Acceptance criteria', 'Findings']);
      expect(headings('Scope'), [null, 'Description', 'Scope', 'Notes', 'Acceptance criteria']); // it has one
      expect(headings('Notes'), [null, 'Description', 'Scope', 'Notes', 'Acceptance criteria']); // not optional
      // The same place the core writes it.
      for (final section in ['Out of scope', 'Docs', 'Findings', 'Open questions']) {
        final i = ws.issue('ORB-007')!;
        final written = setSectionText(i.note, section, 'x') as TextOk;
        final after = changed((_) => written.text);
        expect([for (final b in issueBlocks(after)) b.heading], headings(section), reason: section);
      }
    });
  });
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/issues/issue_rules.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Issue rules: where a new issue goes, template property kinds.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('the ID an issue has now: its own, the new one behind an old ID, none when it is gone', () {
    expect(issueIdNow(ws, null, 'ORB-007'), 'ORB-007');
    // HAR-009 was ORB-020 before it changed pods (format/v2.md F-12).
    expect(ws.issue('HAR-009')!.aliases, ['ORB-020']);
    expect(issueIdNow(ws, null, 'ORB-020'), 'HAR-009');
    expect(issueIdNow(ws, ws, 'HAR-009'), 'HAR-009');
    expect(issueIdNow(ws, ws, 'ORB-999'), isNull);
    // (Undoing a move, where the new ID goes away again, is in shell_view_model_test: it takes two workspaces.)
  });

  test('where a new issue goes: the view\'s project and milestone, its pod\'s own issues, or no pod at all', () {
    expect(createDefaults(ws, const MilestoneTarget('P-ORB-001', 'M1')), (
      pod: 'ORB',
      project: 'P-ORB-001',
      milestone: 'M1',
    ));
    expect(createDefaults(ws, const ProjectTarget('P-ORB-001')), (pod: 'ORB', project: 'P-ORB-001', milestone: null));
    for (final at in const [PodIssuesTarget('HAR'), PodProjectsTarget('HAR'), LibraryTarget('HAR')]) {
      expect(createDefaults(ws, at), (pod: 'HAR', project: null, milestone: null), reason: '$at');
    }
    final i = ws.issue('ORB-007')!;
    expect(createDefaults(ws, const IssueTarget('ORB-007')), (
      pod: 'ORB',
      project: i.projectId,
      milestone: i.milestone,
    ));
    // A view of the whole workspace implies no pod: the issue is the workspace's own, to be moved once it is clear
    // where it belongs. It can always be made.
    for (final at in const [
      WorkspaceTarget(),
      WorkspaceIssuesTarget(),
      SettingsTarget(),
      LibraryTarget(),
      AgentsTarget(),
    ]) {
      expect(createDefaults(ws, at), (pod: noPodKey, project: null, milestone: null), reason: '$at');
    }
    expect(createDefaults(buildWorkspace(const {}), const WorkspaceTarget()).pod, noPodKey);
  });

  test('the quick-add row says where its issue will be', () {
    expect(quickAddPlaceholder(ws, noPodKey), 'New issue');
    expect(quickAddPlaceholder(ws, 'ORB'), 'New issue in Orbit');
    final p = ws.project('P-ORB-001')!;
    expect(quickAddPlaceholder(ws, 'ORB', project: p.id), 'New issue in ${p.title}');
    expect(quickAddPlaceholder(ws, 'ORB', project: p.id, milestone: 'M1'), 'New issue in ${p.milestones['M1']!.title}');
  });

  test('an issue can move anywhere but where it is: its pod\'s projects first, other pods, then no pod', () {
    final i = ws.issue('ORB-008')!; // in P-ORB-001
    final to = moveDestinations(ws, i);
    expect(to.first, (pod: 'ORB', project: 'P-ORB-002'));
    expect(to, isNot(contains((pod: 'ORB', project: 'P-ORB-001'))));
    expect(to.map((d) => moveDestinationLabel(ws, d)), [
      'P-ORB-002 ${ws.project('P-ORB-002')!.title}',
      'Orbit · No project',
      'Harbor · No project',
      'P-HAR-001 ${ws.project('P-HAR-001')!.title}',
      'No pod',
    ]);
    // One of a pod's own issues can go to its projects, not to where it is.
    final own = moveDestinations(ws, ws.issue('ORB-018')!);
    expect(own, isNot(contains((pod: 'ORB', project: null))));
    expect(own.first, (pod: 'ORB', project: 'P-ORB-001'));
    expect(own.last, (pod: noPodKey, project: null));
  });

  test('what a move does to an issue is said before it is made: the ID it will have, and what stays behind', () {
    final i = ws.issue('ORB-008')!; // Backlog, label docs
    expect(moveEffect(ws, i, (pod: 'ORB', project: 'P-ORB-002')), 'The ID stays; every link to it is rewritten.');
    final har = moveEffect(ws, i, (pod: 'HAR', project: 'P-HAR-001'));
    expect(har, startsWith('In Harbor it becomes HAR-011. Links follow, and ORB-008 still finds it.'));
    expect(har, contains('The label docs stays behind.'));
    expect(har, isNot(contains('Triage')));
    expect(moveEffect(ws, i, (pod: noPodKey, project: null)), startsWith('In no pod it becomes NOPOD-001.'));
  });

  test(
    'a move to a pod without the issue\'s status says it goes back to Triage, and that its claim is released',
    () async {
      final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
      final w = buildWorkspace({
        for (final e in await fs.list()) e.path: (await fs.read(e.path))!,
        'Pods/MIN/README.md': '---\ntype: pod\nid: MIN\nname: Minimal\nformat: 2\nstatuses:\n  - Triage\n  - Done\n  - Canceled\n---\n\n# Minimal (MIN)\n',
      });
      final claimed = w.issue('ORB-004')!; // In Progress, claimed
      expect(claimed.claim, isNotNull);
      expect(
        moveEffect(w, claimed, (pod: 'MIN', project: null)),
        contains('Its status becomes Triage: there is no "${claimed.status}" there. Its claim is released.'),
      );
      final free = w.issue('ORB-008')!; // Backlog, nobody's
      final said = moveEffect(w, free, (pod: 'MIN', project: null));
      expect(said, contains('Its status becomes Triage: there is no "Backlog" there.'));
      expect(said, isNot(contains('claim')));
    },
  );

  test('a parent is an epic of the issue\'s own project; in no project, one of its pod\'s own', () {
    List<String> epics(String pod, String? project) => [
      for (final e in parentEpics(ws, pod: pod, project: project)) e.id,
    ];
    expect(epics('ORB', 'P-ORB-001'), ['ORB-001', 'ORB-010']);
    expect(epics('ORB', 'P-ORB-002'), ['ORB-014']);
    expect(epics('ORB', null), isEmpty); // the fixture's epics are all in projects
    expect(epics('HAR', 'P-ORB-001'), isEmpty);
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

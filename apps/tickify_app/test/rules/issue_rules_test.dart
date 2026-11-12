import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/issues/issue_rules.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Issue rules: sections, where a new issue goes, template property kinds, bulk edits.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('a body splits at ## headings; fenced blocks are opaque', () {
    final s = splitSections('intro\n## Why\nbecause\n```\n## not a heading\n```\n## Scope\n- a\n');
    expect(s.map((x) => x.$1), [null, 'Why', 'Scope']);
    expect(s[1].$2, 'because\n```\n## not a heading\n```');
    expect(s[2].$2, '- a\n');
  });

  test('a criteria section without its criteria: the boxes and their indented continuations go, prose stays', () {
    expect(withoutCriteria('Note.\n- [ ] one\n  more of one\n- [x] two\nAfter.\n'), 'Note.\nAfter.\n');
  });

  test('where a new issue goes: the view\'s project and milestone, its team\'s Triage, or the first project', () {
    expect(createDefaults(ws, const MilestoneTarget('P-ORB-001', 'M1')), (
      team: 'ORB',
      project: 'P-ORB-001',
      milestone: 'M1',
    ));
    expect(createDefaults(ws, const ProjectTarget('P-ORB-001')), (team: 'ORB', project: 'P-ORB-001', milestone: null));
    expect(createDefaults(ws, const TriageTarget('HAR')), (team: 'HAR', project: null, milestone: null));
    final i = ws.issue('ORB-007')!;
    expect(createDefaults(ws, const IssueTarget('ORB-007')), (
      team: 'ORB',
      project: i.projectId,
      milestone: i.milestone,
    ));
    final first = ws.projects.values.first;
    expect(createDefaults(ws, const SettingsTarget()), (team: first.teamKey, project: first.id, milestone: null));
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

  test('bulk edits: set only where the value differs; toggle removes from all or adds to those without', () {
    final a = ws.issue('ORB-007')!, b = ws.issue('ORB-003')!;
    final set = setOnEach([a, b], 'status', a.status, (i) => i.status);
    expect(set.map((e) => (e as SetProperty).issue), [if (b.status != a.status) b.id]);
    expect(
      toggleOnEach([a, b], 'labels', 'core', (i) => i.labels.contains('core')).length,
      a.labels.contains('core') && b.labels.contains('core')
          ? 2
          : [a, b].where((i) => !i.labels.contains('core')).length,
    );
    expect(asOneEdit([]), isNull);
    expect(asOneEdit([const SetProperty('ORB-007', 'status', 'Todo')]), isA<SetProperty>());
    expect(
      asOneEdit([const SetProperty('ORB-007', 'status', 'Todo'), const SetProperty('ORB-003', 'status', 'Todo')]),
      isA<Batch>(),
    );
  });
}

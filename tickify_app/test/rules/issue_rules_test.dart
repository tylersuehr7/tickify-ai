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
}

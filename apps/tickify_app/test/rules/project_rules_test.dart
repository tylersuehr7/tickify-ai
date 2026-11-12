import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/projects/project_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Project and milestone statuses and progress.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('a project with no status is in Backlog; each status has a glyph, older names map to the nearest', () {
    final p = ws.project('P-ORB-001')!;
    expect(statusOf(p), p.status);
    expect(statusGlyphFor('Backlog'), 'Backlog');
    expect(statusGlyphFor('Planning'), 'Backlog');
    expect(statusGlyphFor('Scoping'), 'Todo');
    expect(statusGlyphFor('Active'), 'In Progress');
    expect(statusGlyphFor('Completed'), 'Done');
    expect(statusGlyphFor('Live'), 'Live');
    expect(statusGlyphFor('Custom'), 'Custom');
    expect(milestoneGlyphFor('Planned'), 'Backlog');
    expect(milestoneGlyphFor(null), 'Backlog');
    expect(milestoneGlyphFor('In Review'), 'In Review');
  });

  test('underway and finished', () {
    Project withStatus(String? s) {
      final p = ws.project('P-ORB-001')!;
      return Project(
        id: p.id,
        title: p.title,
        folder: p.folder,
        teamKey: p.teamKey,
        status: s,
        targetDate: null,
        repos: const [],
        readme: p.readme,
        template: p.template,
        milestones: const {},
        boardPath: p.boardPath,
      );
    }

    expect(isUnderway(withStatus('In Progress')), isTrue);
    expect(isUnderway(withStatus('Active')), isTrue);
    expect(isUnderway(withStatus('Backlog')), isFalse);
    expect(isUnderway(withStatus(null)), isFalse);
    expect(isFinished(withStatus('Live')), isTrue);
    expect(isFinished(withStatus('Canceled')), isTrue);
    expect(isFinished(withStatus('In Progress')), isFalse);
  });

  test('project progress: done issues out of those not canceled', () {
    final p = ws.project('P-ORB-001')!;
    final issues = ws.issues.values.where((i) => i.projectId == p.id).toList();
    final (:done, :total) = projectProgress(ws, p);
    expect(total, issues.where((i) => i.status != 'Canceled').length);
    expect(done, issues.where((i) => i.status == 'Done').length);
    expect(done, lessThanOrEqualTo(total));
  });

  test(
    'milestone progress: Done and In Review against the issues not canceled; the canceled ones are counted apart',
    () {
      final p = ws.project('P-ORB-001')!;
      final issues = ws.index.workOrder(p, milestone: 'M0');
      final r = milestoneProgress(ws, p, 'M0');
      expect(r.total + r.left, issues.length);
      expect(r.left, issues.where((i) => i.status == 'Canceled').length);
      expect(r.done, issues.where((i) => i.status == 'Done').length);
      expect(r.inReview, issues.where((i) => i.status == 'In Review').length);
    },
  );
}

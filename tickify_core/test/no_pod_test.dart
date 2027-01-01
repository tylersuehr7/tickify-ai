// Issues in no pod (F-10): the workspace's own, `Issues/NOPOD-###.md`; moving an issue to another pod (F-12); blockers
// across pods (F-15).
import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

const _own = '''
---
id: NOPOD-001
title: Renew the signing certificate
type: issue
status: Todo
priority: 2
labels: []
blocked_by: []
waiting_on: []
created: 2026-11-10T09:00:00-05:00
updated: 2026-11-10T09:00:00-05:00
---

# NOPOD-001 Renew the signing certificate

**Priority:** High

## Description

It expires in December.

## Log
- 2026-11-10 09:00 (Human): created.
''';

void main() {
  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
  final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
  const tyler = Human('Tyler');
  late Map<String, String> files;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });

  Map<String, String> withOwn([String text = _own]) => {...files, 'Issues/NOPOD-001.md': text.trimLeft()};
  Plan planned(Workspace ws, Edit edit) {
    final r = plan(ws, edit, tyler, clock);
    if (r is Rejected) fail('refused: ${r.problem}');
    return (r as Planned).plan;
  }

  Problem refused(Workspace ws, Edit edit) => (plan(ws, edit, tyler, clock) as Rejected).problem;
  List<String> problems(Workspace ws) => [for (final p in lint(ws, now: clock.now())) '$p'];

  group('the workspace\'s own issues', () {
    test('a note in the root Issues folder is an issue; one deeper is not', () {
      expect(kindForPath('Issues/NOPOD-001.md'), NoteKind.issue);
      expect(kindForPath('Issues/Old/NOPOD-001.md'), isNot(NoteKind.issue));
    });

    test('it is in no pod: its owner is the workspace, which is not one of the pods', () {
      final ws = buildWorkspace(withOwn());
      final i = ws.issue('NOPOD-001')!;
      expect((i.podKey, i.projectId, i.path), (noPodKey, null, 'Issues/NOPOD-001.md'));
      expect(ws.pod(noPodKey), same(ws.noPod));
      expect(ws.pods.keys, isNot(contains(noPodKey)));
      expect(ws.noPod.isWorkspace, isTrue);
      expect(ws.noPod.issuesFolder, 'Issues');
      expect(ws.pod('ORB')!.issuesFolder, 'Pods/ORB/Issues');
      expect(problems(ws), problems(buildWorkspace(files)));
    });

    test('its workflow is a new pod\'s, until the workspace README says otherwise', () {
      final ws = buildWorkspace(files);
      expect(ws.noPod.statuses, defaultPodStatuses);
      expect(ws.noPod.resolvesBlockers, ['In Review', 'Done', 'Canceled']);
      expect(ws.noPod.agentForbiddenStatuses, ['Done']);
      expect(ws.noPod.labels, isEmpty);

      final readme = files['README.md']!.replaceFirst(
        'format: 2\n',
        'format: 2\nstatuses:\n  - Todo\n  - Doing\nlabels:\n  - home\nresolves_blockers:\n  - Done\n',
      );
      final own = buildWorkspace({...files, 'README.md': readme}).noPod;
      // Triage, Done and Canceled are every pod's (F-9), the workspace's too.
      expect(own.statuses, containsAll(['Todo', 'Doing', 'Triage', 'Done', 'Canceled']));
      expect(own.labels, ['home']);
      expect(own.resolvesBlockers, ['Done']);
    });

    test('NOPOD is not a pod\'s key', () {
      final ws = buildWorkspace({
        ...files,
        'Pods/NOPOD/README.md': files['Pods/HAR/README.md']!.replaceAll('HAR', 'NOPOD'),
      });
      expect(ws.pods.keys, isNot(contains(noPodKey)));
      expect(ws.problems.map((p) => p.code), contains('pod-id-reserved'));
      expect(refused(buildWorkspace(files), const CreatePod('NOPOD', 'Nope')).code, 'pod-key-reserved');
    });

    test('IDs count up from NOPOD-001', () {
      expect(nextIssueId(buildWorkspace(files), noPodKey), 'NOPOD-001');
      expect(nextIssueId(buildWorkspace(withOwn()), noPodKey), 'NOPOD-002');
    });

    test('a created one lints clean, and its creation undoes to nothing', () async {
      final ws = buildWorkspace(files);
      final p = planned(
        ws,
        const CreateIssue(
          noPodKey,
          'File the taxes',
          fields: {
            'blocked_by': ['ORB-008'],
          },
        ),
      );
      expect(p.changes.single.path, 'Issues/NOPOD-001.md');
      final after = buildWorkspace(applyInMemory(files, p.changes));
      expect(problems(after), problems(ws));
      expect(after.issue('NOPOD-001')!.status, 'Triage');

      final fs = MemoryFs(files);
      final done = await apply(fs, ws, const CreateIssue(noPodKey, 'File the taxes'), tyler, clock: clock) as Applied;
      final then = buildWorkspace({for (final e in await fs.list()) e.path: (await fs.read(e.path))!});
      await apply(fs, then, done.plan.inverse, tyler, clock: clock);
      expect({for (final e in await fs.list()) e.path: (await fs.read(e.path))!}, files);
    });

    test('a project needs a pod', () {
      final ws = buildWorkspace(files);
      expect(refused(ws, const CreateIssue(noPodKey, 'Nope', project: 'P-ORB-001')).code, 'not-found');
      expect(refused(ws, const CreateProject(noPodKey, 'Nope')).code, isNotNull);
    });

    test('its statuses and labels are set in the workspace README; it has no project lists', () {
      final ws = buildWorkspace(withOwn());
      final added = applyInMemory(
        withOwn(),
        planned(ws, const SetPodList(noPodKey, 'statuses', [...defaultPodStatuses, 'Someday'])).changes,
      );
      expect(added['README.md'], contains('  - Someday\n'));
      final someday = {
        ...added,
        'Issues/NOPOD-001.md': _own.trimLeft().replaceFirst('status: Todo', 'status: Someday'),
      };
      final p = planned(
        buildWorkspace(someday),
        const SetPodList(noPodKey, 'statuses', [...defaultPodStatuses, 'Later'], renames: {'Someday': 'Later'}),
      );
      final after = buildWorkspace(applyInMemory(someday, p.changes));
      expect(after.noPod.statuses, [...defaultPodStatuses, 'Later']);
      expect(after.issue('NOPOD-001')!.status, 'Later');
      expect(after.pod('ORB')!.statuses, ws.pod('ORB')!.statuses);
      expect(problems(after), problems(ws));

      final labels = planned(ws, const SetPodList(noPodKey, 'labels', ['home', 'errand']));
      expect(buildWorkspace(applyInMemory(withOwn(), labels.changes)).noPod.labels, ['home', 'errand']);
      expect(refused(ws, const SetPodList(noPodKey, 'project_statuses', ['Planned'])).code, 'not-settable');
    });

    test('a status the workspace does not have is a problem, as in a pod', () {
      final ws = buildWorkspace(withOwn(_own.replaceFirst('status: Todo', 'status: Shipping')));
      expect(problems(ws).where((p) => p.contains('NOPOD-001')), isNotEmpty);
    });

    test('loading one pod\'s issues can be the workspace\'s own', () async {
      final ws = await loadScoped(MemoryFs(withOwn()), pods: {noPodKey});
      expect(ws.issue('NOPOD-001')?.title, 'Renew the signing certificate');
      expect(ws.issues.values.where((i) => i.podKey == 'ORB'), isEmpty);
    });
  });

  group('blockers across pods', () {
    test('an issue waits for a blocker in another pod, by that pod\'s rules', () {
      final blocked = _own.replaceFirst('blocked_by: []', 'blocked_by:\n  - "[[ORB-008]]"');
      final ws = buildWorkspace(withOwn(blocked));
      final i = ws.issue('NOPOD-001')!;
      expect(ws.index.blockers(i).map((b) => b.id), ['ORB-008']);
      expect(isReady(ws, i, clock.now()), isFalse);
      expect(problems(ws), problems(buildWorkspace(files)));

      final orb = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md';
      final done = buildWorkspace({
        ...withOwn(blocked),
        orb: files[orb]!.replaceFirst('status: Backlog', 'status: Done'),
      });
      expect(isResolved(done, done.issue('ORB-008')!), isTrue);
      expect(isReady(done, done.issue('NOPOD-001')!, clock.now()), isTrue);
    });

    test('any issue of the workspace can be added as a blocker', () {
      final ws = buildWorkspace(withOwn());
      final p = planned(ws, const AddToList('HAR-001', 'blocked_by', 'NOPOD-001'));
      final after = buildWorkspace(applyInMemory(withOwn(), p.changes));
      expect(after.index.blockers(after.issue('HAR-001')!).map((b) => b.id), contains('NOPOD-001'));
      expect(refused(ws, const AddToList('HAR-001', 'blocked_by', 'ZZZ-404')).code, isNotNull);
    });

    test('a parent epic stays in the issue\'s own pod', () {
      final ws = buildWorkspace(withOwn());
      expect(refused(ws, const SetProperty('HAR-001', 'parent', 'ORB-010')).code, isNotNull);
      final orb = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md';
      final crossed = buildWorkspace({...files, orb: files[orb]!.replaceFirst('[[ORB-001]]', '[[HAR-006]]')});
      expect(lint(crossed, now: clock.now()).map((p) => p.code), contains('parent-other-pod'));
    });
  });

  group('moving to another pod', () {
    test('the issue gets the pod\'s next ID; every link follows; the old ID still finds it', () {
      final ws = buildWorkspace(files);
      final p = planned(ws, const MoveIssue('ORB-008', toProject: 'P-HAR-001'));
      final now = applyInMemory(files, p.changes);
      final after = buildWorkspace(now);
      final moved = after.issue('HAR-011')!;
      expect(moved.path, 'Pods/HAR/Projects/P-HAR-001/Issues/HAR-011.md');
      expect((moved.podKey, moved.projectId, moved.title), ('HAR', 'P-HAR-001', ws.issue('ORB-008')!.title));
      expect(after.index.resolveIssue('ORB-008')?.id, 'HAR-011');
      expect(now.keys.where((k) => k.endsWith('/ORB-008.md')), isEmpty);
      // No note is left linking to the old name.
      for (final MapEntry(key: path, value: text) in now.entries) {
        if (path == moved.path) continue;
        expect(text, isNot(contains('[[ORB-008')), reason: path);
      }
      expect(problems(after), problems(ws));
    });

    test('what the new pod lacks is left behind: a status becomes Triage, a label goes', () {
      final orb = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md';
      final readme = files['Pods/ORB/README.md']!;
      expect(readme, contains('statuses:\n'));
      final own = {
        ...files,
        'Pods/ORB/README.md': readme.replaceFirst('statuses:\n', 'statuses:\n  - Shipping\n'),
        orb: files[orb]!.replaceFirst('status: Backlog', 'status: Shipping'),
      };
      final ws = buildWorkspace(own);
      expect(ws.issue('ORB-008')!.status, 'Shipping');
      final after = buildWorkspace(applyInMemory(own, planned(ws, const MoveIssue('ORB-008', toPod: 'HAR')).changes));
      final moved = after.issue('HAR-011')!;
      expect((moved.status, moved.projectId, moved.milestone), ('Triage', null, null));
      expect(moved.labels, isEmpty);
      expect(moved.path, 'Pods/HAR/Issues/HAR-011.md');
    });

    test('to no pod and back: a new ID each way, both old ones kept as aliases', () {
      final ws = buildWorkspace(files);
      final out = applyInMemory(files, planned(ws, const MoveIssue('ORB-018', toPod: noPodKey)).changes);
      final mid = buildWorkspace(out);
      expect(mid.issue('NOPOD-001')!.path, 'Issues/NOPOD-001.md');
      final back = buildWorkspace(
        applyInMemory(out, planned(mid, const MoveIssue('NOPOD-001', toProject: 'P-ORB-001')).changes),
      );
      // ORB-018 is an alias now, so it is not handed out again.
      final again = back.issues.values.singleWhere((i) => i.note.list('aliases').contains('NOPOD-001'));
      expect(again.id, isNot('ORB-018'));
      expect(again.note.list('aliases'), ['ORB-018', 'NOPOD-001']);
      expect(back.index.resolveIssue('ORB-018')?.id, again.id);
      expect(problems(back), problems(ws));
    });

    test('within its pod the ID stays, whichever way the pod is named', () {
      final ws = buildWorkspace(files);
      final p = planned(ws, const MoveIssue('ORB-008', toPod: 'ORB'));
      expect(p.changes.whereType<Move>().single.path, 'Pods/ORB/Issues/ORB-008.md');
    });

    test('an epic with issues stays; a project must be in the pod named', () {
      final ws = buildWorkspace(files);
      expect(refused(ws, const MoveIssue('ORB-010', toPod: 'HAR')).code, 'epic-has-issues');
      expect(refused(ws, const MoveIssue('ORB-008', toPod: 'HAR', toProject: 'P-ORB-002')).code, 'not-found');
      expect(refused(ws, const MoveIssue('ORB-008', toPod: 'ZZZ')).code, 'not-found');
    });

    test('undo puts back every byte', () async {
      final fs = MemoryFs(files);
      final ws = buildWorkspace(files);
      final done = await apply(fs, ws, const MoveIssue('ORB-008', toProject: 'P-HAR-001'), tyler, clock: clock);
      final then = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
      expect(then.keys, contains('Pods/HAR/Projects/P-HAR-001/Issues/HAR-011.md'));
      final undone = await apply(fs, buildWorkspace(then), (done as Applied).plan.inverse, tyler, clock: clock);
      expect(undone, isA<Applied>());
      expect({for (final e in await fs.list()) e.path: (await fs.read(e.path))!}, files);
    });

    test('two moves in one batch get two IDs', () {
      final ws = buildWorkspace(files);
      final p = planned(ws, const Batch([MoveIssue('ORB-008', toPod: 'HAR'), MoveIssue('ORB-018', toPod: 'HAR')]));
      expect(p.changes.whereType<Move>().map((m) => m.path).toSet(), {
        'Pods/HAR/Issues/HAR-011.md',
        'Pods/HAR/Issues/HAR-012.md',
      });
    });
  });
}

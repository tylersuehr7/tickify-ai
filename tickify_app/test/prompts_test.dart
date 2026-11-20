import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/ai/prompts.dart';
import 'package:tickify_core/tickify_core.dart';

/// The AI prompts: everything an agent needs to work an issue or a milestone, from the workspace itself.
void main() {
  late Workspace ws;
  const root = '/vault';
  setUpAll(() async {
    final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    ws = buildWorkspace({for (final e in await fs.list()) e.path: (await fs.read(e.path))!});
  });

  test('an issue prompt has the issue, its numbered criteria, what it references, and the workflow', () {
    final i = ws.issues.values.firstWhere(
      (i) => i.note.criteria.isNotEmpty && i.projectId != null && i.milestone != null,
    );
    final prompt = issuePrompt(ws, i, root: root);
    expect(prompt, startsWith('You are working on ${i.id} "${i.title}"'));
    expect(prompt, contains('File: $root/${i.path}'));
    for (final (k, c) in i.note.criteria.indexed) {
      expect(prompt, contains('${k + 1}. [${c.checked ? 'x' : ' '}] ${c.text.trim()}'));
    }
    final p = ws.project(i.projectId!)!;
    expect(prompt, contains('Project overview, ${p.id} ${p.title}: $root/${p.readme.path}'));
    expect(prompt, contains('Milestone ${p.milestones[i.milestone]!.title}'));
    expect(prompt, contains('tickify set ${i.id} status "In Review" --workspace "$root"'));
    expect(prompt, contains('Never set Done'));
    expect(prompt, isNot(contains('## Log\n'))); // the Log is summarized, not pasted as a section
  });

  test('blockers and linked issues come with their status', () {
    final i = ws.issues.values.firstWhere((i) => i.blockedBy.isNotEmpty);
    final prompt = issuePrompt(ws, i, root: root);
    final b = ws.index.resolveIssue(i.blockedBy.first, i.podKey)!;
    expect(prompt, contains('Blocked by ${b.id} ${b.title} (${b.status})'));
  });

  test('a Triage issue says so; with no root, paths stay relative', () {
    final i = ws.issues.values.firstWhere((i) => i.inTriage);
    final prompt = issuePrompt(ws, i);
    expect(prompt, contains('Triage'));
    expect(prompt, contains('File: ${i.path}'));
    expect(prompt, isNot(contains('--workspace')));
  });

  test(
    'a milestone prompt has its description, its status from its issues, issues in work order, and the next-issue loop',
    () {
      final p = ws.project('P-ORB-001')!;
      final m = p.milestones['M1']!;
      final prompt = milestonePrompt(ws, p, m, root: root);
      expect(prompt, contains('milestone ${m.title} of ${p.id} ${p.title}'));
      expect(prompt, contains('## Description\nThe writers milestone of Engine.'));
      expect(prompt, contains('## Additional notes\n'));
      expect(prompt, contains('· Status: ${milestoneStatus(ws, p, 'M1')}'));
      expect(prompt, isNot(contains('Exit criteria')));
      final order = ws.index.workOrder(p, milestone: 'M1');
      var last = -1;
      for (final i in order) {
        final at = prompt.indexOf('- ${i.id} ${i.title}');
        expect(at, greaterThan(last), reason: '${i.id} in work order');
        last = at;
      }
      expect(prompt, contains('tickify next --project ${p.id} --milestone M1 --claim --workspace "$root"'));
    },
  );

  test('prompts tell an agent to wait on Human, and show who wrote a Log line as Human or the agent', () {
    final prompt = issuePrompt(ws, ws.issue('ORB-003')!, root: root);
    expect(prompt, contains('`tickify set ORB-003 waiting_on +Human --workspace "$root"`'));
    expect(prompt, contains('- 2026-11-03 (Human): created.'));
    expect(prompt, contains('- 2026-11-05 (agent): both criteria green; In Review.'));
    final p = ws.project('P-ORB-001')!;
    expect(milestonePrompt(ws, p, p.milestones['M1']!, root: root), contains('waiting_on +Human'));
  });
}

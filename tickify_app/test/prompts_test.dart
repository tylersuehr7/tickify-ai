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

  group('write with AI', () {
    test('an issue draft asks for each prose section and for criteria via the CLI, keeping the format', () {
      final i = ws.issue('ORB-007')!;
      final prompt = issueDraftPrompt(ws, i, root: root);
      expect(prompt, startsWith('Write up issue ORB-007 "Lint"'));
      expect(prompt, contains('File: $root/${i.path}'));
      for (final s in ['Description', 'Scope', 'Notes']) {
        expect(prompt, contains('`## $s`:'), reason: s);
      }
      expect(prompt, contains('`## Description`: what this is and why it matters')); // an issue's, not a milestone's
      // The optional sections it does not have, offered in the file's order; the ones it has are not offered twice.
      final optional = prompt.indexOf('- Optional sections, only where they help');
      expect(optional, greaterThan(0));
      var last = optional;
      for (final s in ['Out of scope', 'Docs', 'Findings', 'Open questions']) {
        final at = prompt.indexOf('  - `## $s`:');
        expect(at, greaterThan(last), reason: s);
        last = at;
      }
      expect(prompt, isNot(contains('  - `## Scope`:')));
      expect(prompt, isNot(contains('`## Acceptance criteria`')));
      expect(prompt, isNot(contains('`## Log`')));
      expect(prompt, contains('tickify add-criterion ORB-007 "<criterion>" --workspace "$root"'));
      expect(prompt, contains('Every LT-2 rule reports a coded problem.')); // kept, not duplicated
      expect(prompt, contains('Keep the frontmatter'));
      expect(prompt, contains('Don\'t start the work'));
      // Neighbours in its milestone, so it doesn't overlap them.
      final other = ws.index.workOrder(ws.project('P-ORB-001')!, milestone: i.milestone).firstWhere((x) => x != i);
      expect(prompt, contains('- ${other.id} ${other.title} (${other.status})'));
      expect(prompt, contains('tickify lint --workspace "$root"'));
    });

    test('an old `## Why` is drafted as the Description; an issue without criteria is told they are optional', () {
      final i = ws.issue('ORB-007')!;
      final path = i.path;
      final text = i.note.text
          .replaceFirst('## Description', '## Why')
          .replaceFirst(RegExp(r'## Acceptance criteria\n[\s\S]*?(?=\n## )'), '');
      final old = buildWorkspace({for (final n in ws.notes.values) n.path: n.path == path ? text : n.text});
      final prompt = issueDraftPrompt(old, old.issue('ORB-007')!, root: root);
      expect(prompt, contains('- `## Description` (rename its `## Why` heading): what this is and why it matters'));
      expect(prompt, isNot(contains('`## Why`:')));
      expect(prompt, contains('- Acceptance criteria (optional: for work with a testable outcome): 3-7'));
      expect(prompt, contains('The file has no `## Acceptance criteria` yet'));
    });

    test('prompts tell an agent to wait on Human, and show who wrote a Log line as Human or the agent', () {
      final prompt = issuePrompt(ws, ws.issue('ORB-003')!, root: root);
      expect(prompt, contains('`tickify set ORB-003 waiting_on +Human --workspace "$root"`'));
      expect(prompt, contains('- 2026-11-03 (Human): created.'));
      expect(prompt, contains('- 2026-11-05 (agent): both criteria green; In Review.'));
      final p = ws.project('P-ORB-001')!;
      expect(milestonePrompt(ws, p, p.milestones['M1']!, root: root), contains('waiting_on +Human'));
    });

    test('a project draft writes its README under its headings, from its documents, milestones and issues', () {
      final p = ws.project('P-ORB-001')!;
      final prompt = projectDraftPrompt(ws, p, root: root);
      expect(prompt, startsWith('Write the overview of project P-ORB-001 "${p.title}"'));
      expect(prompt, contains('File: $root/${p.readme.path}'));
      for (final m in p.milestones.values) {
        expect(prompt, contains('- ${m.title} ('), reason: m.id);
      }
      expect(prompt, contains('Don\'t create milestones or issues'));
    });

    test(
      'a project made from the built-in brief is drafted under its sections; its [placeholders] are not content',
      () {
        final p = ws.project('P-ORB-001')!;
        final head = p.readme.text.substring(0, p.readme.text.indexOf('\n---\n') + 5);
        final brief = fillTemplate(defaultProjectTemplate, {'id': p.id, 'title': p.title});
        final fresh = ws.withText(p.readme.path, '$head\n$brief');
        final prompt = projectDraftPrompt(fresh, fresh.project('P-ORB-001')!, root: root);
        expect(prompt, contains('It has only its template headings so far.'));
        expect(prompt, contains('- `# 👀 Background`: why this project exists'));
        expect(prompt, contains('- `# 📊 Success Metrics`: how its success is measured'));
        expect(prompt, contains('- `# ⚖️ Open Decisions`: a checklist'));
        expect(prompt, isNot(contains('`# ${p.id} ${p.title}`'))); // the title is not a section
        expect(prompt, contains('Replace each `[…]` placeholder'));
      },
    );

    test('a milestone draft writes its Description and Additional notes, and no other section', () {
      final p = ws.project('P-ORB-001')!, m = p.milestones['M1']!;
      final prompt = milestoneDraftPrompt(ws, p, m, root: root);
      expect(prompt, startsWith('Write up milestone ${m.title}'));
      expect(prompt, contains('`## Description`'));
      expect(prompt, contains('`## Additional notes`'));
      expect(prompt, contains('Its Description now:\nThe writers milestone of Engine.'));
      expect(prompt, isNot(contains('Exit criteria')));
      expect(prompt, isNot(contains('`## Goal`')));
      for (final i in ws.index.workOrder(p, milestone: 'M1')) {
        expect(prompt, contains('- ${i.id} ${i.title} (${i.status})'), reason: i.id);
      }
      expect(prompt, contains('M0')); // the other milestone, not to overlap
    });
  });
}

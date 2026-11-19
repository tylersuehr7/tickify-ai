import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/markdown/note_body.dart';

const _priorities = ['None', 'Urgent', 'High', 'Medium', 'Low'];

/// A first paragraph of [text], at most [max] characters: enough to orient, not to drown.
String _excerpt(String text, {int max = 600}) {
  final t = text.trim();
  if (t.length <= max) return t;
  final cut = t.lastIndexOf('\n\n', max);
  return '${t.substring(0, cut > max ~/ 3 ? cut : max).trim()}\n…';
}

String _abs(String? root, String path) => root == null ? path : p.join(root, path);

/// The notes [n] links to (resolved), as `- Title: path` lines, issues with their status.
List<String> _linked(Workspace ws, Note n, String? root, {Set<String> skip = const {}}) {
  final out = <String>[];
  final seen = <String>{...skip};
  for (final l in linksIn(n.text)) {
    final r = ws.resolver.resolve(l.target.split('#').first);
    if (r is! Resolved || !seen.add(r.path)) continue;
    final target = ws.notes[r.path];
    final issue = ws.issues.values.where((i) => i.path == r.path).firstOrNull;
    out.add(
      issue != null
          ? '- ${issue.id} ${issue.title} (${issue.status}): ${_abs(root, r.path)}'
          : '- ${target?.h1 ?? p.basenameWithoutExtension(r.path)}: ${_abs(root, r.path)}',
    );
  }
  return out;
}

/// How an agent works an issue in a TickifyAI workspace, with the `tickify` CLI.
String _workflow(String id, String? root) {
  final ws = root == null ? '' : ' --workspace "$root"';
  return '''
## How to work it
1. Claim it: `tickify set $id status "In Progress"$ws` (set `TICKIFY_AGENT` and `TICKIFY_SESSION` first).
2. Read it again with `tickify show $id$ws`: its numbered criteria and its Log hold earlier sessions' state.
3. Stay in scope. Write the tests first, then the smallest change that meets each criterion.
4. For each criterion you meet: `tickify check $id <n>$ws`.
5. Once, at the end: `tickify log $id "<what changed, numbers, what is left>"$ws`.
6. Done: `tickify set $id status "In Review"$ws`. Never set Done: a human does that.
7. Blocked on a decision? `tickify log` the question, `tickify set $id waiting_on +<lead>$ws`, and stop there.''';
}

/// A prompt for an AI agent to work issue [i]: what it is, everything it references, and how to work it. Paths are
/// absolute when [root] (the workspace folder) is given, so the agent can open them.
String issuePrompt(Workspace ws, Issue i, {String? root}) {
  final team = ws.team(i.teamKey);
  final project = i.projectId == null ? null : ws.project(i.projectId!);
  final milestone = project?.milestones[i.milestone];
  final parent = i.parent == null ? null : ws.index.resolveIssue(i.parent!, i.teamKey);
  final blockers = [for (final raw in i.blockedBy) ws.index.resolveIssue(raw, i.teamKey) ?? raw];
  final n = i.note;
  final where = project == null ? '${team?.name ?? i.teamKey} Triage' : '${project.id} ${project.title}';
  final facts = [
    'Status: ${i.status}',
    'Priority: ${_priorities[i.priority.clamp(0, 4)]}',
    if (milestone != null) 'Milestone: ${milestone.title}',
    if (i.labels.isNotEmpty) 'Labels: ${i.labels.join(', ')}',
    if (parent != null) 'Epic: ${parent.id} ${parent.title}',
  ];
  final body = noteBody(n);
  final criteria = n.criteria;
  final skip = {i.path, ?project?.readme.path, ?milestone?.note.path, ?parent?.path};
  final linked = _linked(ws, n, root, skip: skip);
  final out = StringBuffer()
    ..writeln('You are working on ${i.id} "${i.title}" in $where, tracked in a TickifyAI workspace (an Obsidian vault')
    ..writeln(
      'of Markdown files${root == null ? '' : ' at $root'}). Every issue, milestone and document is a file you can read.',
    )
    ..writeln()
    ..writeln('## The issue')
    ..writeln('File: ${_abs(root, i.path)}')
    ..writeln(facts.join(' · '));
  if (body.isNotEmpty) {
    out
      ..writeln()
      ..writeln(body.replaceAll(RegExp(r'\n## (Acceptance|Exit) criteria\n[\s\S]*?(?=\n## |$)'), '').trim());
  }
  if (criteria.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Acceptance criteria (check each with `tickify check ${i.id} <n>`)');
    for (final (k, c) in criteria.indexed) {
      out.writeln('${k + 1}. [${c.checked ? 'x' : ' '}] ${c.text.trim()}');
    }
  }
  final context = <String>[
    if (project != null) '- Project overview, ${project.id} ${project.title}: ${_abs(root, project.readme.path)}',
    if (milestone != null) '- Milestone ${milestone.title}: ${_abs(root, milestone.note.path)}',
    if (parent != null) '- Epic ${parent.id} ${parent.title} (${parent.status}): ${_abs(root, parent.path)}',
    for (final b in blockers)
      b is Issue
          ? '- Blocked by ${b.id} ${b.title} (${b.status}): ${_abs(root, b.path)}'
          : '- Blocked by $b (not found)',
    ...linked,
  ];
  if (context.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Read first')
      ..writeln(context.join('\n'));
  }
  if (milestone != null) {
    final goal = milestone.note.sections.where((s) => s.name == 'Goal').firstOrNull;
    if (goal != null) {
      final lines = milestone.note.text.split('\n');
      final next = milestone.note.sections.where((s) => s.line > goal.line).firstOrNull?.line ?? lines.length;
      final text = lines.sublist(goal.line + 1, next).join('\n').trim();
      if (text.isNotEmpty) {
        out
          ..writeln()
          ..writeln('## The milestone\'s goal')
          ..writeln(_excerpt(text));
      }
    }
  }
  final log = n.log;
  if (log.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Log so far (latest last)');
    for (final e in log.skip(log.length > 6 ? log.length - 6 : 0)) {
      out.writeln('- ${e.date}${e.author == null ? '' : ' (${e.author})'}: ${e.text}');
    }
  }
  out
    ..writeln()
    ..write(_workflow(i.id, root));
  return out.toString().trim();
}

/// A prompt for an AI agent to work through milestone [m] of [project]: its goal, its exit criteria, its issues in
/// work order with their state, and the loop to follow.
String milestonePrompt(Workspace ws, Project project, Milestone m, {String? root}) {
  final issues = ws.index.workOrder(project, milestone: m.id);
  final open = issues.where((i) => !const {'Done', 'Canceled'}.contains(i.status)).toList();
  final n = m.note;
  final lines = n.text.split('\n');
  String section(String name) {
    final s = n.sections.where((x) => x.name == name).firstOrNull;
    if (s == null) return '';
    final next = n.sections.where((x) => x.line > s.line).firstOrNull?.line ?? lines.length;
    return lines.sublist(s.line + 1, next).join('\n').trim();
  }

  final ws0 = root == null ? '' : ' --workspace "$root"';
  final out = StringBuffer()
    ..writeln('You are working through milestone ${m.title} of ${project.id} ${project.title}, tracked in a TickifyAI')
    ..writeln('workspace (an Obsidian vault of Markdown files${root == null ? '' : ' at $root'}).')
    ..writeln()
    ..writeln('Milestone file: ${_abs(root, n.path)} · Status: ${m.status ?? '—'}');
  final goal = section('Goal');
  if (goal.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Goal')
      ..writeln(goal);
  }
  if (n.criteria.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Exit criteria');
    for (final (k, c) in n.criteria.indexed) {
      out.writeln('${k + 1}. [${c.checked ? 'x' : ' '}] ${c.text.trim()}');
    }
  }
  out
    ..writeln()
    ..writeln('## Issues, in work order (${open.length} open of ${issues.length})');
  for (final i in issues) {
    final crit = i.note.criteria;
    final blocked = i.blockedBy.isEmpty ? '' : ' · blocked by ${i.blockedBy.join(', ')}';
    final progress = crit.isEmpty ? '' : ' · ${crit.where((c) => c.checked).length}/${crit.length} criteria';
    out.writeln('- ${i.id} ${i.title} — ${i.status}$progress$blocked: ${_abs(root, i.path)}');
  }
  out
    ..writeln()
    ..writeln('Project overview (the requirements): ${_abs(root, project.readme.path)}')
    ..writeln()
    ..writeln('## How to work it')
    ..writeln(
      '1. Take the next issue in work order: `tickify next --project ${project.id} --milestone ${m.id} --claim$ws0` '
      '(it skips blocked, claimed and waiting issues).',
    )
    ..writeln('2. Work it as its own file says: `tickify show <ID>$ws0`, tests first, `tickify check <ID> <n>` per')
    ..writeln('   criterion met, one `tickify log <ID> "..."` at the end, then `tickify set <ID> status "In Review"`.')
    ..writeln('3. Repeat until `tickify next` has nothing left. Never set Done: a human does that.')
    ..writeln('4. Blocked on a decision? Log the question, set `waiting_on`, and move to the next issue.');
  return out.toString().trim();
}

/// What a prompt asks of the agent: to work the item, or to write its content.
enum PromptKind {
  /// Do the work ("Build with AI").
  work,

  /// Draft the item's own text ("Write with AI").
  draft,
}

/// The text of section `## [name]` of [n] (to the next `##`), trimmed; empty when there is none.
String _section(Note n, String name) {
  final s = n.sections.where((x) => x.name == name).firstOrNull;
  if (s == null) return '';
  final lines = n.text.replaceAll('\r\n', '\n').split('\n');
  final next = n.sections.where((x) => x.line > s.line).firstOrNull?.line ?? lines.length;
  return lines.sublist(s.line + 1, next).join('\n').trim();
}

/// What a well-written section of each common name holds.
const _sectionGuide = {
  'Why': 'the problem, who has it and what it costs them, and why it matters now (2-4 sentences)',
  'Scope': 'a short list of what is in: the behaviour to build, concretely',
  'Out of scope': 'what a reader might assume is included but is not, so nobody builds it',
  'Notes': 'constraints, edge cases, prior decisions and pointers a builder needs (or leave it empty)',
  'Goal': 'the outcome when this is done, for the user, in 2-3 sentences',
  'Summary': 'leave it empty: it is written when the milestone ends',
  // A project's brief (the built-in project template).
  'Background': 'why this project exists: the problem it solves, for whom, and why now (a short paragraph)',
  'Goals': 'the outcomes it is after, as a short list',
  'Success Metrics': 'how its success is measured: trackable numbers or signals, with targets where possible',
  'Requirements': 'what it needs and why, as a list: requirements, not tasks',
  'UI/UX Design': 'the flows and screens at a high level: a Mermaid diagram (```mermaid) and/or links to mockups',
  'Related Documents': 'links to related documents: [[wikilinks]] to its documents, specs and issues',
  'Open Decisions': 'a checklist (`- [ ]`) of open questions; tick (`- [x]`) the decided ones and note the decision',
};

/// What to write under [heading]; a leading emoji (`👀 Background`) does not change it.
String _guide(String heading) =>
    _sectionGuide[heading.replaceFirst(RegExp(r'^[^A-Za-z0-9]+'), '')] ??
    'what the heading asks for, briefly and concretely';

/// The headings of a project overview to write under, as typed (`# 👀 Background`, `## Problem`): its `#` and `##`
/// lines after the title, outside code blocks.
List<String> _overviewHeadings(String body) {
  final out = <String>[];
  var fenced = false;
  for (final line in body.split('\n')) {
    if (line.trimLeft().startsWith('```')) fenced = !fenced;
    if (!fenced && RegExp(r'^#{1,2} \S').hasMatch(line)) out.add(line.trim());
  }
  return out;
}

/// Whether [body] says anything beyond its headings and `[…]` placeholders.
bool _hasContent(String body) => body
    .split('\n')
    .any((l) => l.trim().isNotEmpty && !l.startsWith('#') && !RegExp(r'^\s*\[[^\]]*\]\s*$').hasMatch(l));

/// The draft rules every "Write with AI" prompt ends with.
String _draftRules(String? root) {
  final ws = root == null ? '' : ' --workspace "$root"';
  return '''
## Rules
- Keep the frontmatter, the `# Title` line and the line under it exactly as they are (TickifyAI format v1, format/v1.md).
- Keep every heading; write under them. Keep text that is already good; improve the rest.
- Be concrete and brief. Use the project's own words and terms; no filler, no marketing.
- Don't start the work, and don't change status, priority, labels, dates or claims.
- Unsure about something? Write your best draft and list your open questions at the end of your reply, not in the file.
- Finish with `tickify lint$ws`: it must report no problems.''';
}

/// "Write with AI" for issue [i]: a prompt for an agent to draft its Why, Scope… and acceptance criteria from what it
/// references (project, milestone, epic, neighbours), in its file.
String issueDraftPrompt(Workspace ws, Issue i, {String? root}) {
  final team = ws.team(i.teamKey);
  final project = i.projectId == null ? null : ws.project(i.projectId!);
  final milestone = project?.milestones[i.milestone];
  final parent = i.parent == null ? null : ws.index.resolveIssue(i.parent!, i.teamKey);
  final n = i.note;
  final where = project == null ? '${team?.name ?? i.teamKey} Triage' : '${project.id} ${project.title}';
  final wsArg = root == null ? '' : ' --workspace "$root"';
  final prose = [
    for (final s in n.sections)
      if (!const {'Acceptance criteria', 'Exit criteria', 'Log', 'Issues'}.contains(s.name)) s.name,
  ];
  final body = noteBody(n).replaceAll(RegExp(r'\n## (Acceptance|Exit) criteria\n[\s\S]*?(?=\n## |$)'), '').trim();
  final hasText = [for (final s in prose) _section(n, s)].any((t) => t.isNotEmpty);
  final siblings = project == null
      ? <Issue>[]
      : [
          for (final x in ws.index.workOrder(project, milestone: i.milestone))
            if (x.id != i.id) x,
        ];
  final out = StringBuffer()
    ..writeln('Write up issue ${i.id} "${i.title}" in $where, tracked in a TickifyAI workspace (an Obsidian vault of')
    ..writeln('Markdown files${root == null ? '' : ' at $root'}). Draft its content in its file so that an engineer or')
    ..writeln('an agent can pick it up cold: why it matters, what is in and out, and how we will know it is done.')
    ..writeln()
    ..writeln('## The issue')
    ..writeln('File: ${_abs(root, i.path)}')
    ..writeln(
      [
        'Status: ${i.status}',
        'Priority: ${_priorities[i.priority.clamp(0, 4)]}',
        if (milestone != null) 'Milestone: ${milestone.title}',
        if (i.labels.isNotEmpty) 'Labels: ${i.labels.join(', ')}',
        if (parent != null) 'Epic: ${parent.id} ${parent.title}',
      ].join(' · '),
    )
    ..writeln()
    ..writeln(hasText ? 'What it says now:' : 'It has only its title so far.');
  if (hasText) out.writeln(body);
  final context = <String>[
    if (project != null) '- Project overview (the requirements): ${_abs(root, project.readme.path)}',
    if (milestone != null) '- Milestone ${milestone.title}: ${_abs(root, milestone.note.path)}',
    if (parent != null) '- Epic ${parent.id} ${parent.title}: ${_abs(root, parent.path)}',
    ..._linked(ws, n, root, skip: {i.path, ?project?.readme.path, ?milestone?.note.path, ?parent?.path}),
  ];
  if (context.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Read first (context: don\'t edit these)')
      ..writeln(context.join('\n'));
  }
  if (siblings.isNotEmpty) {
    out
      ..writeln()
      ..writeln(
        '## Its neighbours${milestone == null ? ' in the project' : ' in ${milestone.title}'} (don\'t overlap them)',
      );
    for (final x in siblings.take(20)) {
      out.writeln('- ${x.id} ${x.title} (${x.status})');
    }
  }
  out
    ..writeln()
    ..writeln('## What to write')
    ..writeln('Edit ${_abs(root, i.path)} in place:');
  for (final s in prose) {
    out.writeln('- `## $s`: ${_guide(s)}.');
  }
  final criteria = n.criteria;
  out
    ..writeln('- Acceptance criteria: 3-7, each one observable, testable outcome (not a task), added one by one with')
    ..writeln('  `tickify add-criterion ${i.id} "<criterion>"$wsArg`.');
  if (criteria.isNotEmpty) {
    out.writeln('  It has these already; keep them and add only what is missing:');
    for (final c in criteria) {
      out.writeln('  - ${c.text.trim()}');
    }
  }
  out
    ..writeln()
    ..write(_draftRules(root));
  return out.toString().trim();
}

/// "Write with AI" for project [p]: a prompt for an agent to draft its overview (the README: the requirements) from
/// its documents, milestones and issues.
String projectDraftPrompt(Workspace ws, Project p, {String? root}) {
  final team = ws.team(p.teamKey);
  final n = p.readme;
  final body = noteBody(n).trim();
  final headings = _overviewHeadings(body);
  final docs = [
    for (final d in ws.notes.values)
      if (d.kind == NoteKind.document &&
          (d.path.startsWith('${projectLibrary(p)}/') || d.path.startsWith('${p.folder}/Resources/')))
        d,
  ]..sort((a, b) => a.path.compareTo(b.path));
  final issues = ws.index.workOrder(p);
  final hasText = _hasContent(body);
  final out = StringBuffer()
    ..writeln('Write the overview of project ${p.id} "${p.title}" (team ${team?.name ?? p.teamKey}), tracked in a')
    ..writeln(
      'TickifyAI workspace (an Obsidian vault of Markdown files${root == null ? '' : ' at $root'}). The overview is',
    )
    ..writeln('the project\'s README: its requirements, what everyone reads before working on it.')
    ..writeln()
    ..writeln('## The project')
    ..writeln('File: ${_abs(root, n.path)}')
    ..writeln(
      [
        'Status: ${p.status ?? '—'}',
        if (p.targetDate != null) 'Target: ${p.targetDate}',
        if (p.labels.isNotEmpty) 'Labels: ${p.labels.join(', ')}',
      ].join(' · '),
    )
    ..writeln()
    ..writeln(hasText ? 'What it says now:' : 'It has only its template headings so far.');
  if (hasText) out.writeln(_excerpt(body, max: 4000));
  final context = <String>[
    if (team != null) '- Team README (workflow, conventions): ${_abs(root, team.readme.path)}',
    for (final d in docs) '- ${d.h1 ?? d.path.split('/').last}: ${_abs(root, d.path)}',
  ];
  if (context.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Read first (context: don\'t edit these)')
      ..writeln(context.join('\n'));
  }
  if (p.milestones.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Milestones');
    for (final m in p.milestones.values.toList()..sort((a, b) => a.number.compareTo(b.number))) {
      out.writeln('- ${m.title} (${m.status ?? '—'}): ${_abs(root, m.note.path)}');
    }
  }
  if (issues.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## Issues so far (${issues.length})');
    for (final i in issues.take(25)) {
      out.writeln('- ${i.id} ${i.title} (${i.status})');
    }
    if (issues.length > 25) out.writeln('- …and ${issues.length - 25} more');
  }
  out
    ..writeln()
    ..writeln('## What to write')
    ..writeln('Edit the body of ${_abs(root, n.path)} in place, under its headings:');
  // No headings: the brief new projects start with.
  final sections = headings.isEmpty ? _overviewHeadings(defaultProjectTemplate).skip(1).toList() : headings;
  if (headings.isEmpty) out.writeln('- It has none yet: add these, each with what it asks for.');
  for (final h in sections) {
    out.writeln('- `$h`: ${_guide(h.replaceFirst(RegExp(r'^#+ '), ''))}.');
  }
  out.writeln('- Replace each `[…]` placeholder with what it asks for.');
  out
    ..writeln('- Requirements, not a task list: what and why, for whom, how success is measured, constraints, risks.')
    ..writeln('- Don\'t create milestones or issues. If the overview implies some, list them at the end of your reply.')
    ..writeln()
    ..write(_draftRules(root));
  return out.toString().trim();
}

/// "Write with AI" for milestone [m] of [project]: a prompt for an agent to draft its Goal, Exit criteria and Out of
/// scope from the project overview and the milestone's issues.
String milestoneDraftPrompt(Workspace ws, Project project, Milestone m, {String? root}) {
  final n = m.note;
  final issues = ws.index.workOrder(project, milestone: m.id);
  final others = [
    for (final x in project.milestones.values.toList()..sort((a, b) => a.number.compareTo(b.number)))
      if (x.id != m.id) x,
  ];
  final out = StringBuffer()
    ..writeln(
      'Write up milestone ${m.title} of project ${project.id} ${project.title}, tracked in a TickifyAI workspace',
    )
    ..writeln(
      '(an Obsidian vault of Markdown files${root == null ? '' : ' at $root'}). Draft its content in its file: the',
    )
    ..writeln('outcome it delivers, how we know it is done, and what it deliberately leaves out.')
    ..writeln()
    ..writeln('## The milestone')
    ..writeln('File: ${_abs(root, n.path)} · Status: ${m.status ?? '—'}');
  for (final s in const ['Goal', 'Out of scope']) {
    final text = _section(n, s);
    if (text.isNotEmpty) {
      out
        ..writeln()
        ..writeln('Its $s now:')
        ..writeln(text);
    }
  }
  out
    ..writeln()
    ..writeln('## Read first (context: don\'t edit these)')
    ..writeln('- Project overview (the requirements): ${_abs(root, project.readme.path)}');
  if (others.isNotEmpty) {
    out
      ..writeln()
      ..writeln('## The project\'s other milestones (don\'t overlap them)');
    for (final x in others) {
      out.writeln('- ${x.title} (${x.status ?? '—'}): ${_abs(root, x.note.path)}');
    }
  }
  out
    ..writeln()
    ..writeln('## Its issues (${issues.length})');
  if (issues.isEmpty) out.writeln('None yet.');
  for (final i in issues) {
    out.writeln('- ${i.id} ${i.title} (${i.status}): ${_abs(root, i.path)}');
  }
  out
    ..writeln()
    ..writeln('## What to write')
    ..writeln('Edit ${_abs(root, n.path)} in place:')
    ..writeln('- `## Goal`: ${_guide('Goal')}.')
    ..writeln('- `## Exit criteria`: 3-6 `- [ ] ` lines, each an observable, checkable outcome. Keep the ones there.')
    ..writeln('- `## Out of scope`: ${_guide('Out of scope')}.')
    ..writeln('- Leave `## Issues` (an embed of the board) and `## Summary` as they are.')
    ..writeln('- Don\'t create issues. If the goal needs issues it does not have, list them at the end of your reply.')
    ..writeln()
    ..write(_draftRules(root));
  return out.toString().trim();
}

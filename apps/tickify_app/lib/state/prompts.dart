import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../views/markdown_view.dart' show noteBody;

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

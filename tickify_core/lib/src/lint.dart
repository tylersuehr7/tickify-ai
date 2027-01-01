import 'agent_guide.dart';
import 'edit.dart';
import 'links.dart';
import 'model.dart';
import 'note.dart';
import 'parse.dart';
import 'problem.dart';
import 'rules.dart';
import 'workspace.dart';

const _priorityNames = ['None', 'Urgent', 'High', 'Medium', 'Low'];
const _standardKeys = {
  'id', 'title', 'type', 'status', 'milestone', 'priority', 'labels', 'blocked_by', 'parent', 'waiting_on', //
  'claimed_by', 'claimed_at', 'estimate', 'aliases', 'created', 'updated',
};
const _requiredKeys = ['id', 'title', 'type', 'status', 'priority', 'created', 'updated'];
final _conflictName = RegExp(r'(\(conflict[^)]*\)|\(conflicted copy[^)]*\)|\.sync-conflict-)', caseSensitive: false);
final _numberedCopy = RegExp(r'^(.*) \d+(\.[^.]+)$');

/// Every problem in [ws] at [now]: parse and loading problems plus the PRD LT-2 rules and LT-4 (extra properties are
/// reported, never dropped). Sorted by path, then line. Fixes come in M2 (LT-3).
List<Problem> lint(Workspace ws, {required DateTime now}) {
  final out = <Problem>[...ws.problems];
  void add(String code, String message, String path, {int? line, Severity severity = Severity.error}) =>
      out.add(Problem(code, message, path: path, line: line, severity: severity));

  // Links in every note except templates (F-29, F-30).
  for (final n in ws.notes.values.where((n) => n.kind != NoteKind.template)) {
    for (final (line, l) in linksWithLines(n.text)) {
      if (l.target.isEmpty) continue; // same-note heading link
      switch (ws.resolver.resolve(l.target)) {
        case Unresolved():
          add('link-unresolved', '$l resolves to nothing', n.path, line: line);
        case Ambiguous(:final candidates):
          add('link-ambiguous', '$l matches ${candidates.join(', ')}', n.path, line: line);
        case Resolved(caseInsensitive: true, :final path):
          add('link-case', '$l matches $path only case-insensitively', n.path, line: line, severity: Severity.warning);
        case Resolved():
          break;
      }
    }
  }

  // Conflict copies (FI-8): sync/iCloud names, or "Name 2.md" beside "Name.md".
  final allPaths = {...ws.notes.keys, ...ws.otherPaths};
  for (final path in allPaths) {
    final name = path.split('/').last;
    final copy = _numberedCopy.firstMatch(name);
    final dir = path.contains('/') ? path.substring(0, path.lastIndexOf('/') + 1) : '';
    if (_conflictName.hasMatch(name) || (copy != null && allPaths.contains('$dir${copy[1]}${copy[2]}'))) {
      add('conflict-copy', 'looks like a sync conflict copy', path, severity: Severity.warning);
    }
  }

  for (final i in ws.issues.values) {
    _lintIssue(ws, i, now, add);
  }
  _lintCycles(ws, add);

  // Documents with a status (F-34): a status their workflow has, a version that reads, one newer version at most.
  final superseding = <String, String>{};
  for (final n in reviewableDocuments(ws)) {
    final version = n.string('version');
    if (version != null && nextDocumentVersion(version, major: false) == null) {
      add(
        'version-invalid',
        'version "$version" is not <major>.<minor> (1.0, 2.3)',
        n.path,
        line: n.fields['version']?.startLine,
      );
    }
    if (supersededPath(ws, n) case final old?) {
      if (superseding[old] case final other?) {
        add('supersedes-twice', '$other supersedes $old too: a version has one newer version', n.path);
      }
      superseding[old] = n.path;
    }
    final status = n.string('status');
    final workflow = documentWorkflow(ws, n)!;
    if (status == null || workflow.statuses.contains(status)) continue;
    add(
      'document-status-unknown',
      '"$status" is not one of ${workflow.owner} document statuses (${workflow.statuses.join(', ')})',
      n.path,
      line: n.fields['status']?.startLine,
    );
  }

  // Pods (F-5): the ID is the folder's name; the required statuses are there. The workspace README too, when it
  // names the statuses of the issues in no pod (F-1).
  for (final pod in [...ws.pods.values, if (ws.noPod.readme.fields.containsKey('statuses')) ws.noPod]) {
    final n = pod.readme;
    if (!pod.isWorkspace && n.fields.containsKey('id') && n.string('id') != pod.key) {
      add('id-mismatch', 'id should be ${pod.key}, the folder\'s name', n.path, line: n.fields['id']?.startLine);
    }
    final missing = requiredStatuses.where((s) => !n.list('statuses').contains(s)).toList();
    if (missing.isNotEmpty) {
      add(
        'status-required-missing',
        'statuses must include ${missing.join(', ')}',
        n.path,
        line: n.fields['statuses']?.startLine,
        severity: Severity.warning,
      );
    }
  }
  // Projects and milestones (F-32, F-27): IDs are the names of their folder and file.
  for (final project in ws.projects.values) {
    final n = project.readme;
    if (n.fields.containsKey('id') && n.string('id') != project.id) {
      add('id-mismatch', 'id should be ${project.id}, the folder\'s name', n.path, line: n.fields['id']?.startLine);
    }
    for (final m in project.milestones.values) {
      final name = m.note.path.split('/').last;
      if (name != '${project.id}-${m.id}.md') {
        add('id-mismatch', 'a milestone\'s file is <project>-<id>.md: ${project.id}-${m.id}.md', m.note.path);
      }
    }
  }
  // The guide for agents (F-39): there, and saying what this TickifyAI says.
  if (ws.info.writable) {
    final version = agentGuideVersionIn(ws.notes[agentGuidePath]?.text ?? '');
    if (version == null) {
      add(
        'agent-guide-missing',
        'no guide for agents: $agentGuidePath says how to work in this workspace',
        agentGuidePath,
        severity: Severity.warning,
      );
    } else if (version < agentGuideVersion) {
      add(
        'agent-guide-outdated',
        'the guide for agents is from an older TickifyAI',
        agentGuidePath,
        line: 0,
        severity: Severity.warning,
      );
    }
  }
  // Markdown where the layout places none (F-3). In the root `Issues/` it is a warning: the folder meant nothing
  // before the workspace had issues of its own (F-10), so a note there may be older than the rule.
  for (final n in ws.notes.values.where((n) => n.kind == NoteKind.other)) {
    final inPod = n.path.startsWith('$podsFolder/');
    if (!inPod && !n.path.startsWith('$issuesFolder/')) continue;
    add(
      'file-misplaced',
      'not an issue, a milestone, a README or in a Library: move it into one',
      n.path,
      severity: inPod ? Severity.error : Severity.warning,
    );
  }
  // Media (F-8): every file a note shows is in Media/, and everything there is shown by a note.
  final shown = <String>{};
  for (final n in ws.notes.values.where((n) => n.kind != NoteKind.template)) {
    for (final (line, l) in linksWithLines(n.text)) {
      final r = l.target.isEmpty ? null : ws.resolver.resolve(l.target);
      if (r is! Resolved || r.path.endsWith('.md')) continue;
      shown.add(r.path);
      if (!r.path.startsWith('$mediaFolder/')) {
        add('media-outside', '${r.path} is not in $mediaFolder/', n.path, line: line, severity: Severity.warning);
      }
    }
  }
  for (final path in ws.otherPaths) {
    if (path.startsWith('$mediaFolder/') && !shown.contains(path)) {
      add('media-unused', 'no note shows this file', path, severity: Severity.warning);
    }
  }

  for (var k = 0; k < out.length; k++) {
    final fix = _fixFor(ws, out[k]);
    if (fix != null) {
      final p = out[k];
      out[k] = Problem(p.code, p.message, path: p.path, line: p.line, severity: p.severity, fix: fix);
    }
  }

  out.sort((a, b) {
    final c = a.path.compareTo(b.path);
    return c != 0 ? c : (a.line ?? -1).compareTo(b.line ?? -1);
  });
  return out;
}

typedef _Add = void Function(String code, String message, String path, {int? line, Severity severity});

void _lintIssue(Workspace ws, Issue i, DateTime now, _Add add) {
  final n = i.note;
  final pod = ws.pod(i.podKey)!;
  final project = i.projectId == null ? null : ws.projects[i.projectId];
  int? lineOf(String key) => n.fields[key]?.startLine;
  int? itemLine(String key, int index) {
    final f = n.fields[key];
    if (f == null) return null;
    return f.endLine > f.startLine ? f.startLine + 1 + index : f.startLine;
  }

  for (final k in _requiredKeys) {
    if (!n.fields.containsKey(k) || n[k] == null || '${n[k]}'.isEmpty) add('field-missing', '$k is required', i.path);
  }
  final type = n.string('type');
  if (type != null && !const {'issue', 'epic', 'ticket'}.contains(type)) {
    add('type-invalid', 'type must be issue or epic', i.path, line: lineOf('type'));
  }
  final priority = n['priority'];
  if (priority != null && (priority is! int || priority < 0 || priority > 4)) {
    add('priority-invalid', 'priority must be 0–4', i.path, line: lineOf('priority'));
  }
  if (i.status.isNotEmpty && !pod.statuses.contains(i.status)) {
    add('status-unknown', '"${i.status}" is not one of ${pod.possessive} statuses', i.path, line: lineOf('status'));
  }
  for (final (k, label) in i.labels.indexed) {
    if (!pod.labels.contains(label)) {
      add('label-unknown', '"$label" is not one of ${pod.possessive} labels', i.path, line: itemLine('labels', k));
    }
  }

  // Milestone (F-10, F-13).
  if (i.milestone != null) {
    if (project == null) {
      add('triage-milestone', 'an issue outside a project has no milestone', i.path, line: lineOf('milestone'));
    } else if (!project.milestones.containsKey(i.milestone)) {
      add('milestone-unknown', '${i.milestone} is not a milestone of ${project.id}', i.path, line: lineOf('milestone'));
    }
  }

  // The ID is the file's name (F-11, F-13); the H1 carries it and the title (F-20).
  if (n.fields.containsKey('id') && n.string('id') != i.id) {
    add('id-mismatch', 'id should be ${i.id}, the file\'s name', i.path, line: lineOf('id'));
  }
  // Its prefix is its pod's ID, `NOPOD` in no pod (F-11): a file put in another pod by hand keeps the old one.
  if (!i.id.startsWith('${pod.key}-')) {
    add(
      'issue-id-other-pod',
      '${i.id} is not one of ${pod.possessive} IDs (${pod.key}-###): '
          '`tickify move` gives an issue its new pod\'s next ID',
      i.path,
      line: lineOf('id'),
      severity: Severity.warning,
    );
  }
  if (n.h1 != null && n.h1 != '${i.id} ${i.title}') {
    add('h1-mismatch', 'H1 should be "# ${i.id} ${i.title}"', i.path, line: n.h1Line);
  }

  // Header line (F-21).
  final h = n.headerLine;
  if (h == null) {
    add('header-line-missing', 'no header line under the H1', i.path, line: n.h1Line, severity: Severity.warning);
  } else {
    final wrong = <String>[];
    if (h.priority != _priorityName(i.priority)) wrong.add('priority');
    final milestonePath = h.milestone == null ? null : _resolvedPath(ws, h.milestone!);
    final expectedMilestone = project?.milestones[i.milestone]?.note.path;
    if (milestonePath != expectedMilestone) wrong.add('milestone');
    if (h.epic != (i.type == IssueType.epic)) wrong.add('epic');
    final parentFromHeader = h.parent == null ? null : ws.index.resolveIssue(h.parent!)?.id;
    final parentFromField = i.parent == null ? null : ws.index.resolveIssue(i.parent!)?.id;
    if (parentFromHeader != parentFromField) wrong.add('parent');
    if (wrong.isNotEmpty) {
      add(
        'header-line-mismatch',
        'header line disagrees with the frontmatter: ${wrong.join(', ')}',
        i.path,
        line: h.line,
      );
    }
  }

  // Parent (F-15, F-16).
  if (i.parent != null) {
    final p = ws.index.resolveIssue(i.parent!);
    if (p != null && p.type != IssueType.epic) {
      add('parent-not-epic', '${p.id} is not an epic', i.path, line: lineOf('parent'));
    } else if (p != null && p.podKey != i.podKey) {
      add(
        'parent-other-pod',
        '${p.id} is in another pod: an epic and its issues are in one',
        i.path,
        line: lineOf('parent'),
      );
    }
  }

  // Blockers.
  for (final (k, raw) in i.blockedBy.indexed) {
    final b = ws.index.resolveIssue(raw);
    if (b != null && b.status == 'Canceled') {
      add(
        'blocker-canceled',
        '${b.id} is Canceled',
        i.path,
        line: itemLine('blocked_by', k),
        severity: Severity.warning,
      );
    }
  }

  // An epic has no criteria of its own (F-26).
  if (i.type == IssueType.epic) {
    final exit = n.sections.where((s) => s.name == 'Exit criteria').firstOrNull;
    if (exit != null) {
      add(
        'epic-exit-criteria',
        'an epic has no exit criteria: it is finished when its issues are',
        i.path,
        line: exit.line,
        severity: Severity.warning,
      );
    }
  }

  // Criteria and evidence.
  final open = n.criteria.where((c) => !c.checked).toList();
  if (i.status == 'In Review' && open.isNotEmpty) {
    add('in-review-open-criteria', 'In Review with ${open.length} open criteria', i.path, line: open.first.line);
  }
  final checked = n.criteria.where((c) => c.checked).toList();
  if (i.type != IssueType.epic && checked.isNotEmpty && n.log.length < 2) {
    add(
      'criterion-without-evidence',
      'checked criteria but no Log line besides the first',
      i.path,
      line: checked.first.line,
      severity: Severity.warning,
    );
  }

  // updated vs the Log (F-19).
  final updated = n.string('updated');
  if (updated != null && n.log.isNotEmpty) {
    final newest = n.log.map((l) => l.date).reduce((a, b) => a.compareTo(b) >= 0 ? a : b);
    // `updated` may carry a time (F-19); the Log's dates don't have to.
    if ((updated.length > 10 ? updated.substring(0, 10) : updated).compareTo(newest) < 0) {
      add(
        'updated-stale',
        'updated $updated is older than the newest Log line ($newest)',
        i.path,
        line: lineOf('updated'),
        severity: Severity.warning,
      );
    }
  }

  // Log authors (F-24): a member, an agent or the word `agent`. Any pod's, since issues move between pods.
  final authors = {
    'agent',
    waitingOnHuman,
    for (final t in ws.pods.values) ...t.members,
    for (final t in [...ws.pods.values, ws.noPod]) ...t.agents,
  };
  for (final l in n.log) {
    if (l.author == null || authors.contains(l.author)) continue;
    add(
      'log-author-unknown',
      '"${l.author}" is not a member or an agent; the text in a Log line\'s parentheses is who wrote it',
      i.path,
      line: l.line,
      severity: Severity.warning,
    );
  }

  // Claims (F-18).
  final by = n.string('claimed_by'), at = n.string('claimed_at');
  if ((by == null) != (at == null)) {
    add(
      'claim-incomplete',
      'claimed_by and claimed_at must appear together',
      i.path,
      line: lineOf(by == null ? 'claimed_at' : 'claimed_by'),
    );
  } else if (i.claim != null) {
    if (i.claim!.at == null) {
      add('claim-invalid', 'claimed_at "$at" is not an ISO 8601 date-time', i.path, line: lineOf('claimed_at'));
    } else if (!isClaimLive(ws, i, now)) {
      add(
        'claim-stale',
        'claim by $by is older than ${pod.claimTtlHours} h',
        i.path,
        line: lineOf('claimed_at'),
        severity: Severity.warning,
      );
    }
  }

  // LT-4: properties the template doesn't define are reported, never dropped.
  final template = project?.template;
  if (template != null) {
    for (final f in n.fields.values) {
      if (!_standardKeys.contains(f.key) && template[f.key] == null) {
        add(
          'property-extra',
          '${f.key} is not defined by ${project!.id}\'s template (kept)',
          i.path,
          line: f.startLine,
          severity: Severity.info,
        );
      }
    }
  }
}

String? _priorityName(int p) => p >= 0 && p < _priorityNames.length ? _priorityNames[p] : null;

String? _resolvedPath(Workspace ws, String link) {
  final l = WikiLink.parse(link);
  final r = l == null ? null : ws.resolver.resolve(l.target);
  return r is Resolved ? r.path : null;
}

void _lintCycles(Workspace ws, _Add add) {
  // Tarjan-free: an issue is in a cycle if it can reach itself through blocked_by.
  for (final start in ws.issues.values) {
    final seen = <String>{};
    final stack = [...ws.index.blockers(start)];
    var cyclic = false;
    while (stack.isNotEmpty && !cyclic) {
      final b = stack.removeLast();
      if (b.id == start.id) cyclic = true;
      if (seen.add(b.id)) stack.addAll(ws.index.blockers(b));
    }
    if (cyclic) {
      add(
        'blocked-by-cycle',
        '${start.id} is part of a blocked_by cycle',
        start.path,
        line: start.note.fields['blocked_by']?.startLine,
      );
    }
  }
}

/// The fix for [p] when its rule has exactly one right answer (PRD LT-3), else null.
Edit? _fixFor(Workspace ws, Problem p) {
  final issue = ws.issues.values.where((i) => i.path == p.path).firstOrNull;
  String? rawLink() {
    final end = p.message.indexOf(']]');
    return end < 0 ? null : p.message.substring(0, end + 2);
  }

  switch (p.code) {
    case 'status-required-missing':
      final pod = [...ws.pods.values, ws.noPod].where((t) => t.readme.path == p.path).firstOrNull;
      return pod == null ? null : SetPodList(pod.key, 'statuses', pod.statuses);
    case 'h1-mismatch' when issue != null:
      return SetTitle(issue.id, issue.title);
    case 'header-line-missing' || 'header-line-mismatch' || 'updated-stale' when issue != null:
      return Touch(issue.id);
    case 'agent-guide-missing' || 'agent-guide-outdated':
      return const WriteAgentGuide();
    case 'epic-exit-criteria' when issue != null:
      return RetireExitCriteria(issue.id);
    case 'yaml-unquoted-link' when issue != null:
      return RequoteField(issue.id, p.message.substring(0, p.message.indexOf(':')));
    case 'claim-stale' || 'claim-invalid' || 'claim-incomplete' when issue != null:
      return ReleaseIssue(issue.id);
    case 'triage-milestone' when issue != null:
      return MoveIssue(issue.id);
    case 'blocker-canceled' when issue != null:
      return RemoveFromList(issue.id, 'blocked_by', p.message.split(' ').first);
    case 'link-case':
      final l = WikiLink.parse(rawLink() ?? '');
      final r = l == null ? null : ws.resolver.resolve(l.target);
      if (l == null || r is! Resolved) return null;
      final stem = r.path.endsWith('.md') ? r.path.substring(0, r.path.length - 3) : r.path;
      return RewriteLink(p.path, l.target, l.target.contains('/') ? stem : stem.split('/').last);
    case 'link-unresolved':
      // Repairable only when the link names an issue that still exists under its ID (F-15), e.g. after a rename
      // that was interrupted between files.
      final l = WikiLink.parse(rawLink() ?? '');
      final source = ws.notes[p.path];
      if (l == null || source == null) return null;
      final id = l.target.split('/').last.split(' ').first;
      final target = ws.issues[id];
      if (target == null) return null;
      final stem = target.path.substring(0, target.path.length - 3);
      return RewriteLink(p.path, l.target, l.target.contains('/') ? stem : stem.split('/').last);
  }
  return null;
}

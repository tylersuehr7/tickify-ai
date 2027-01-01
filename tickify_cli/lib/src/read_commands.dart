import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import 'cli.dart';
import 'diff.dart';

const _priorityNames = ['None', 'Urgent', 'High', 'Medium', 'Low'];

/// JSON for an issue in lists.
Map<String, Object?> issueSummary(Workspace ws, Issue i, DateTime now) => {
  'id': i.id,
  'title': i.title,
  'type': i.type.name,
  'status': i.status,
  'project': i.projectId,
  'milestone': i.milestone,
  'priority': i.priority,
  'labels': i.labels,
  'blocked_by': [for (final b in ws.index.blockers(i)) b.id],
  'waiting_on': i.waitingOn,
  'claimed_by': i.claim?.by,
  'ready': isReady(ws, i, now),
  'path': i.path,
};

/// Issues in board order: pod, then project (issues in none last), then milestone number, then ID.
List<Issue> boardOrder(Workspace ws, Iterable<Issue> issues) {
  int milestone(Issue i) =>
      i.projectId == null ? 1 << 20 : (ws.project(i.projectId!)?.milestones[i.milestone]?.number ?? 1 << 19);
  return issues.toList()..sort((a, b) {
    for (final c in [
      a.podKey.compareTo(b.podKey),
      (a.projectId ?? '~').compareTo(b.projectId ?? '~'),
      milestone(a).compareTo(milestone(b)),
      a.number.compareTo(b.number),
    ]) {
      if (c != 0) return c;
    }
    return 0;
  });
}

/// `tickify list`.
class ListCommand extends TickifyCommand {
  /// Creates the command.
  ListCommand() {
    argParser
      ..addOption('pod', help: 'Pod key ($noPodKey: the issues in no pod).')
      ..addOption('project', help: 'Project ID (P-KEY-###).')
      ..addOption('milestone', help: 'Milestone (M<n>) within --project.')
      ..addMultiOption('status', help: 'Only these statuses (repeatable).')
      ..addMultiOption('label', help: 'Only issues with all these labels (repeatable).')
      ..addFlag('ready', negatable: false, help: 'Only ready issues (Todo, unclaimed, not waiting, unblocked).');
  }

  @override
  final name = 'list';
  @override
  final description = 'List issues in work order.';

  @override
  Future<int> run() async {
    final c = await ctx();
    final a = argResults!;
    final project = a['project'] as String?, pod = a['pod'] as String?, milestone = a['milestone'] as String?;
    final ws = project != null
        ? await c.loadFor(projects: {project}, bodies: false)
        : pod != null
        ? await c.loadFor(pods: {pod}, bodies: false)
        : await c.load();
    if (project != null && ws.project(project) == null) {
      throw CliError('NOT_FOUND', 'no project $project', Exit.notFound);
    }
    if (pod != null && ws.pod(pod) == null) throw CliError('NOT_FOUND', 'no pod $pod', Exit.notFound);
    final statuses = (a['status'] as List<String>).toSet(), labels = a['label'] as List<String>;
    final now = c.clock.now();
    final issues = boardOrder(
      ws,
      ws.issues.values.where(
        (i) =>
            (pod == null || i.podKey == pod) &&
            (project == null || i.projectId == project) &&
            (milestone == null || i.milestone == milestone) &&
            (statuses.isEmpty || statuses.contains(i.status)) &&
            labels.every(i.labels.contains) &&
            (!(a['ready'] as bool) || isReady(ws, i, now)),
      ),
    );
    final rows = [
      for (final i in issues)
        '${i.id.padRight(8)} ${i.status.padRight(11)} ${(i.milestone ?? '-').padRight(3)} '
            '${_priorityNames[i.priority.clamp(0, 4)].padRight(6)} ${i.type == IssueType.epic ? '[epic] ' : ''}${i.title}'
            '${i.labels.isEmpty ? '' : '  #${i.labels.join(' #')}'}'
            '${isReady(ws, i, now) ? '  (ready)' : ''}${i.claim == null ? '' : '  (claimed by ${i.claim!.by})'}',
    ];
    c.ok([for (final i in issues) issueSummary(ws, i, now)], rows.isEmpty ? 'no issues' : rows.join('\n'));
    return Exit.ok;
  }
}

/// `tickify show <ID>`.
class ShowCommand extends TickifyCommand {
  @override
  final name = 'show';
  @override
  final description = 'Show one issue: properties, blockers, criteria and Log.';
  @override
  final invocation = 'tickify show <ID>';

  @override
  Future<int> run() async {
    final c = await ctx();
    if (argResults!.rest.length != 1) usageException('show takes one issue ID');
    final given = argResults!.rest.single;
    // Every issue's frontmatter: `blocks` and `children` are reverse lookups, and a blocker can be in any pod.
    final (ws, id) = await c.loadIssue(given, everyIssue: true);
    final i = ws.issue(id) ?? (throw CliError('NOT_FOUND', 'no issue $id', Exit.notFound));
    final now = c.clock.now();
    final blockers = [
      for (final b in ws.index.blockers(i))
        {'id': b.id, 'title': b.title, 'status': b.status, 'resolved': isResolved(ws, b)},
    ];
    final data = {
      ...issueSummary(ws, i, now),
      'parent': i.parent == null ? null : ws.index.resolveIssue(i.parent!)?.id,
      'claimed_at': i.claim?.atRaw,
      'blockers': blockers,
      'blocks': ws.index.blocks(i.id),
      'children': ws.index.children(i.id),
      'criteria': [
        for (final (n, cr) in i.note.criteria.indexed)
          {'n': n + 1, 'checked': cr.checked, 'text': cr.text, 'section': cr.section},
      ],
      'log': [
        for (final l in i.note.log) {'date': l.date, 'author': l.author, 'session': l.session, 'text': l.text},
      ],
      'created': i.note.string('created'),
      'updated': i.note.string('updated'),
    };
    final t = StringBuffer()
      ..writeln('${i.id} ${i.title}')
      ..writeln(
        'status: ${i.status} · priority: ${_priorityNames[i.priority.clamp(0, 4)]} · '
        '${i.projectId == null ? 'No project' : '${i.projectId} ${i.milestone ?? ''}'}'
        '${i.type == IssueType.epic ? ' · epic' : ''}',
      )
      ..writeln('path: ${i.path}');
    if (i.labels.isNotEmpty) t.writeln('labels: ${i.labels.join(', ')}');
    if (data['parent'] != null) t.writeln('parent: ${data['parent']}');
    if (i.claim != null) {
      t.writeln('claimed by ${i.claim!.by} at ${i.claim!.atRaw}${isClaimLive(ws, i, now) ? '' : ' (expired)'}');
    }
    if (i.waitingOn.isNotEmpty) t.writeln('waiting on: ${i.waitingOn.join(', ')}');
    for (final b in blockers) {
      t.writeln('blocked by ${b['id']} (${b['status']})${b['resolved'] == true ? ' ✓' : ''}');
    }
    if (ws.index.blocks(i.id).isNotEmpty) t.writeln('blocks: ${ws.index.blocks(i.id).join(', ')}');
    if (ws.index.children(i.id).isNotEmpty) t.writeln('children: ${ws.index.children(i.id).join(', ')}');
    t.writeln(isReady(ws, i, now) ? 'ready: yes' : 'ready: no');
    if (i.note.criteria.isNotEmpty) t.writeln('criteria:');
    for (final (n, cr) in i.note.criteria.indexed) {
      t.writeln('  ${n + 1}. [${cr.checked ? 'x' : ' '}] ${cr.text.replaceAll('\n', '\n       ')}');
    }
    if (i.note.log.isNotEmpty) t.writeln('log:');
    for (final l in i.note.log) {
      t.writeln(
        '  ${l.date}${l.author == null ? '' : ' (${l.author}${l.session == null ? '' : ', ${l.session}'})'}: ${l.text}',
      );
    }
    c.ok(data, t.toString().trimRight());
    return Exit.ok;
  }
}

/// `tickify lint [<path>…] [--fix]`.
class LintCommand extends TickifyCommand {
  /// Creates the command.
  LintCommand() {
    argParser.addFlag('fix', negatable: false, help: 'Apply every single-answer fix (PRD LT-3).');
  }

  @override
  final name = 'lint';
  @override
  final description = 'Report problems; exit 3 while any error or warning remains.';
  @override
  final invocation = 'tickify lint [<path>…] [--fix]';

  @override
  Future<int> run() async {
    final c = await ctx();
    var ws = await c.load();
    final scope = [for (final r in argResults!.rest) p.posix.joinAll(p.split(p.relative(p.absolute(r), from: c.root)))];
    bool inScope(Problem pr) =>
        scope.isEmpty || scope.any((s) => s == '.' || pr.path == s || pr.path.startsWith('$s/'));
    var problems = lint(ws, now: c.clock.now()).where(inScope).toList();
    final fixed = <String>[];
    var diff = '';
    if (argResults!['fix'] as bool) {
      final fixes = [for (final pr in problems) ?pr.fix];
      if (fixes.isNotEmpty) {
        if (c.dryRun) {
          final r = plan(ws, Batch(fixes), c.actor, c.clock);
          if (r is Rejected) throw CliError.fromProblem(r.problem);
          diff = planDiff(ws, (r as Planned).plan);
        } else {
          final r = await apply(c.fs, ws, Batch(fixes), c.actor, clock: c.clock);
          switch (r) {
            case Applied(:final workspace, :final plan):
              ws = workspace;
              fixed.addAll({for (final ch in plan.changes) ch.path});
            case Conflict(:final path, :final key):
              throw CliError(
                'CONFLICT',
                '$key changed in $path while fixing; run lint again',
                Exit.conflict,
                path: path,
              );
            case Rejected(:final problem):
              throw CliError.fromProblem(problem);
          }
          problems = lint(ws, now: c.clock.now()).where(inScope).toList();
        }
      }
    }
    final blocking = problems.where((pr) => pr.severity != Severity.info).length;
    c.ok(
      {
        'problems': [
          for (final pr in problems)
            {
              'code': pr.code,
              'severity': pr.severity.name,
              'path': pr.path,
              'line': pr.line == null ? null : pr.line! + 1,
              'message': pr.message,
              'fixable': pr.fix != null,
            },
        ],
        if (fixed.isNotEmpty) 'fixed': fixed,
        if (diff.isNotEmpty) 'diff': diff,
      },
      [
        if (diff.isNotEmpty) diff.trimRight(),
        if (fixed.isNotEmpty) 'fixed: ${fixed.join(', ')}',
        for (final pr in problems) '${pr.severity.name}: $pr${pr.fix != null ? '  (fixable)' : ''}',
        problems.isEmpty ? 'no problems' : '${problems.length} problems',
      ].join('\n'),
    );
    return blocking > 0 ? Exit.refused : Exit.ok;
  }
}

/// A plan as a unified diff over every file it changes.
String planDiff(Workspace ws, Plan plan) {
  final texts = <String, String?>{};
  final out = StringBuffer();
  for (final ch in plan.changes) {
    switch (ch) {
      case Patch(:final path, :final text):
        out.write(unifiedDiff(path, texts[path] ?? ws.notes[path]?.text, text));
        texts[path] = text;
      case Create(:final path, :final text):
        out.write(unifiedDiff(path, null, text));
      case Delete(:final path):
        out.write(unifiedDiff(path, texts[path] ?? ws.notes[path]?.text, null));
      case Move(:final from, :final path):
        out.writeln('rename $from → $path');
      case MakeFolder(:final path):
        out.writeln('new folder $path');
      case RemoveFolder(:final path):
        out.writeln('remove folder $path');
      case MoveFolder(:final from, :final path):
        out.writeln('rename folder $from → $path');
    }
  }
  return out.toString();
}

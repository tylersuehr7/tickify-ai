import 'dart:convert';
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

import 'cli.dart';
import 'read_commands.dart';

/// Applies [edit] (or, with `--dry-run`, shows its diff) and prints [describe]'s data and text on success.
Future<int> runEdit(
  Ctx c,
  Workspace ws,
  Edit edit,
  (Map<String, Object?>, String) Function(Workspace after, Plan plan) describe,
) async {
  if (c.dryRun) {
    final r = plan(ws, edit, c.actor, c.clock);
    if (r is Rejected) throw CliError.fromProblem(r.problem);
    final p = (r as Planned).plan;
    final diff = planDiff(ws, p);
    c.ok({
      'dry_run': true,
      'changes': [for (final ch in p.changes) ch.path],
      'diff': diff,
    }, diff.isEmpty ? 'no change' : diff.trimRight());
    return Exit.ok;
  }
  switch (await apply(c.fs, ws, edit, c.actor, clock: c.clock)) {
    case Applied(:final workspace, :final plan):
      final (data, text) = describe(workspace, plan);
      c.ok(data, plan.changes.isEmpty ? 'no change' : text);
      return Exit.ok;
    case Conflict(:final path, :final key, :final mine, :final theirs):
      throw CliError(
        'CONFLICT',
        '$key changed in $path by someone else ("$theirs"); this edit wanted "$mine"',
        Exit.conflict,
        path: path,
        details: {'key': key, 'mine': mine, 'theirs': theirs},
      );
    case Rejected(:final problem):
      throw CliError.fromProblem(problem);
  }
}

Issue _issue(Workspace ws, String id) => ws.issue(id) ?? (throw CliError('NOT_FOUND', 'no issue $id', Exit.notFound));

List<String> _args(TickifyCommand cmd, int n, String usage) {
  final rest = cmd.argResults!.rest;
  if (rest.length != n) cmd.usageException(usage);
  return rest;
}

/// `tickify new "<title>"`.
class NewCommand extends TickifyCommand {
  /// Creates the command.
  NewCommand() {
    argParser
      ..addOption('project', help: 'Project ID; omit for an issue in no project.')
      // Accepted for scripts written when Triage was a place; it is what leaving --project out already does.
      ..addFlag('triage', negatable: false, hide: true, help: 'The same as no --project.')
      ..addOption(
        'pod',
        help:
            'Pod key: with no --project, the issue goes in no project and starts in Triage. '
            'With neither, it is in no pod: one of the workspace\'s own ($noPodKey-###).',
      )
      ..addOption('milestone', help: 'Milestone in the project.')
      ..addOption('priority', help: '0 None, 1 Urgent, 2 High, 3 Medium, 4 Low.')
      ..addOption('status', help: 'Initial status (default Backlog).')
      ..addOption('type', allowed: ['issue', 'epic'], help: 'issue or epic.')
      ..addOption('parent', help: 'Epic ID.')
      ..addMultiOption('label', help: 'Label (repeatable).')
      ..addMultiOption('blocked-by', help: 'Blocking issue ID (repeatable).');
  }

  @override
  final name = 'new';
  @override
  final description =
      'Create an issue with the next ID: in a project, in a pod (no project), or with neither in no pod at all.';
  @override
  final invocation = 'tickify new "<title>" [--project P-KEY-### [--milestone M1] | --pod KEY] [options]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final a = argResults!;
    final title = _args(this, 1, 'new takes one title')[0];
    final projectId = a['project'] as String?;
    // A full load: the next ID must account for old IDs kept in `aliases` on issues in any pod (F-12).
    final ws = await c.load();
    if (projectId != null && (a['triage'] as bool)) usageException('give --project or --triage, not both');
    final project = projectId == null ? null : ws.project(projectId);
    if (projectId != null && project == null) throw CliError('NOT_FOUND', 'no project $projectId', Exit.notFound);
    // Neither a project nor a pod: the workspace's own, in no pod (F-10).
    final pod = project?.podKey ?? a['pod'] as String? ?? noPodKey;
    final priority = a['priority'] == null ? null : int.tryParse(a['priority'] as String);
    if (a['priority'] != null && priority == null) usageException('--priority must be 0–4');
    final fields = <String, Object?>{
      'milestone': ?a['milestone'] as String?,
      'priority': ?priority,
      'status': ?a['status'] as String?,
      'type': ?a['type'] as String?,
      'parent': ?a['parent'] as String?,
      if ((a['label'] as List<String>).isNotEmpty) 'labels': a['label'],
      if ((a['blocked-by'] as List<String>).isNotEmpty) 'blocked_by': a['blocked-by'],
    };
    return runEdit(c, ws, CreateIssue(pod, title, project: projectId, fields: fields), (after, plan) {
      final path = plan.changes.whereType<Create>().single.path;
      final id = idOfPath(path);
      return ({'id': id, 'path': path}, 'created $id ($path)');
    });
  }
}

/// A usage problem found while building an edit.
final class UsageError implements Exception {
  /// Creates the error.
  UsageError(this.message);

  /// What's wrong.
  final String message;
}

const _listKeys = {'labels', 'blocked_by', 'waiting_on', 'aliases'};

/// `tickify set <ID> <key> <value>`.
class SetCommand extends TickifyCommand {
  @override
  final name = 'set';
  @override
  final description =
      'Set a property; for lists, +item adds and -item removes. `title` changes the H1 too. `null` clears.';
  @override
  final invocation = 'tickify set <ID> <key> <value|+item|-item|null>';

  @override
  Future<int> run() async {
    final c = await ctx();
    final [given, key, raw] = _args(this, 3, 'set takes an issue ID, a key and a value');
    final referenced = raw.startsWith('+')
        ? raw.substring(1)
        : raw.startsWith(removalMark)
        ? raw.substring(removalMark.length)
        : raw;
    // The issue and what the edit names. A new title too: a file is named by its ID (F-11), so no link changes.
    final names = (key == 'blocked_by' || key == 'parent') && raw != 'null';
    final (ws, id) = await c.loadIssue(given, and: {if (names) referenced});
    final i = _issue(ws, id);
    final template = i.projectId == null ? null : ws.project(i.projectId!)?.template;
    final isList = _listKeys.contains(key) || template?[key]?.type == PropertyType.list || i.note[key] is List;
    final Edit edit;
    if (key == 'title') {
      edit = SetTitle(id, raw);
    } else if (isList && (raw.startsWith('+') || raw.startsWith(removalMark))) {
      edit = raw.startsWith('+')
          ? AddToList(id, key, raw.substring(1))
          : RemoveFromList(id, key, raw.substring(removalMark.length));
    } else if (isList) {
      usageException('$key is a list: use +item or -item');
    } else {
      final Object? value = switch ((key, raw)) {
        (_, 'null') => null,
        ('priority', _) =>
          int.tryParse(raw) ?? (throw CliError('PRIORITY_INVALID', 'priority must be 0–4', Exit.refused)),
        ('estimate', _) =>
          num.tryParse(raw) ?? (throw CliError('ESTIMATE_INVALID', 'estimate must be a number', Exit.refused)),
        _ when template?[key]?.type == PropertyType.number => num.tryParse(raw) ?? raw,
        _ => raw,
      };
      edit = SetProperty(id, key, value);
    }
    return runEdit(
      c,
      ws,
      edit,
      (after, plan) => (
        {'id': id, 'key': key, 'value': after.issue(id)?.note[key]},
        '$id $key: ${after.issue(id)?.note[key] ?? '(cleared)'}',
      ),
    );
  }
}

/// `tickify move <ID>`.
class MoveCommand extends TickifyCommand {
  /// Creates the command.
  MoveCommand() {
    argParser
      ..addOption('project', help: 'Target project ID (in any pod).')
      ..addOption('pod', help: 'Target pod key: its own issues, in no project.')
      ..addFlag('no-pod', negatable: false, help: 'Move it out of every pod, to the workspace\'s own issues.')
      ..addFlag('triage', negatable: false, help: 'Move it out of its project, to its pod\'s own issues.')
      ..addOption('milestone', help: 'Milestone in the target project.')
      ..addOption(
        'parent',
        help: 'Epic where it goes: in the target project, or one of the pod\'s own with no project.',
      );
  }

  @override
  final name = 'move';
  @override
  final description =
      'Move an issue to a project, to a pod\'s own issues or out of every pod. Within its pod its ID stays; in '
      'another pod it gets that pod\'s next ID (links to it follow, and the old ID still finds it).';
  @override
  final invocation =
      'tickify move <ID> (--project P-KEY-### [--milestone M1] | --pod KEY | --no-pod | --triage) [--parent ID]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [given] = _args(this, 1, 'move takes one issue ID');
    final id = ws.index.resolveIssue(given)?.id ?? given;
    final from = _issue(ws, id).path;
    final a = argResults!;
    final noPod = a['no-pod'] as bool, triage = a['triage'] as bool;
    final places = [a['project'] != null || a['pod'] != null, noPod, triage].where((x) => x).length;
    if (places != 1) usageException('give one of --project, --pod, --no-pod or --triage');
    final edit = MoveIssue(
      id,
      toPod: noPod ? noPodKey : a['pod'] as String?,
      toProject: a['project'] as String?,
      milestone: a['milestone'] as String?,
      parent: a['parent'] as String?,
    );
    return runEdit(c, ws, edit, (after, plan) {
      // In another pod it has a new ID (F-12): the file it moved to is named by it.
      final to = plan.changes.whereType<Move>().firstOrNull?.path ?? from;
      final now = idOfPath(to);
      return (
        {'id': now, 'was': ?(now == id ? null : id), 'from': from, 'to': to},
        '${now == id ? id : '$id → $now'} → $to',
      );
    });
  }
}

/// `tickify log <ID> "<text>"`.
class LogCommand extends TickifyCommand {
  @override
  final name = 'log';
  @override
  final description = 'Append a Log line attributed to you (agents: with the session).';
  @override
  final invocation = 'tickify log <ID> "<text>"';

  @override
  Future<int> run() async {
    final c = await ctx();
    final [given, text] = _args(this, 2, 'log takes an issue ID and the text');
    final (ws, id) = await c.loadIssue(given);
    _issue(ws, id);
    return runEdit(c, ws, AppendLog(id, text), (after, plan) {
      final l = after.issue(id)!.note.log.last;
      final line =
          '- ${l.date}${l.time == null ? '' : ' ${l.time}'}${l.author == null ? '' : ' (${l.author}${l.session == null ? '' : ', session ${l.session}'})'}: ${l.text}';
      return ({'id': id, 'line': line}, line);
    });
  }
}

/// `tickify check <ID> <n|text>`.
class CheckCommand extends TickifyCommand {
  /// Creates the command.
  CheckCommand() {
    argParser.addFlag('uncheck', negatable: false, help: 'Uncheck instead.');
  }

  @override
  final name = 'check';
  @override
  final description = 'Check a criterion by number (1-based) or a unique text prefix.';
  @override
  final invocation = 'tickify check <ID> <n|text> [--uncheck]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final [given, which] = _args(this, 2, 'check takes an issue ID and a criterion number or text');
    final (ws, id) = await c.loadIssue(given);
    final criteria = _issue(ws, id).note.criteria;
    var index = (int.tryParse(which) ?? 0) - 1;
    if (int.tryParse(which) == null) {
      final matches = [
        for (final (k, cr) in criteria.indexed)
          if (cr.text.startsWith(which)) k,
      ];
      if (matches.length != 1) {
        throw CliError(
          matches.isEmpty ? 'NOT_FOUND' : 'AMBIGUOUS',
          matches.isEmpty ? 'no criterion starts with "$which"' : '${matches.length} criteria start with "$which"',
          Exit.notFound,
        );
      }
      index = matches.single;
    }
    final checked = !(argResults!['uncheck'] as bool);
    return runEdit(
      c,
      ws,
      ToggleCriterion(id, index, checked),
      (after, plan) => (
        {'id': id, 'n': index + 1, 'checked': checked},
        '$id criterion ${index + 1} ${checked ? 'checked' : 'unchecked'}',
      ),
    );
  }
}

/// `tickify add-criterion <ID> "<text>"`.
class AddCriterionCommand extends TickifyCommand {
  @override
  final name = 'add-criterion';
  @override
  final description = 'Append an acceptance criterion (an epic has none: it is finished when its issues are).';
  @override
  final invocation = 'tickify add-criterion <ID> "<text>"';

  @override
  Future<int> run() async {
    final c = await ctx();
    final [given, text] = _args(this, 2, 'add-criterion takes an issue ID and the text');
    final (ws, id) = await c.loadIssue(given);
    _issue(ws, id);
    return runEdit(c, ws, AddCriterion(id, text), (after, plan) {
      final n = after.issue(id)!.note.criteria.length;
      return ({'id': id, 'n': n}, '$id criterion $n added');
    });
  }
}

/// `tickify section <ID> "<Section>" "<text>"`.
class SectionCommand extends TickifyCommand {
  /// Creates the command.
  SectionCommand() {
    argParser.addOption('file', help: 'Read the text from this file (- for standard input) instead.');
  }

  @override
  final name = 'section';
  @override
  final description =
      'Write a section of an issue\'s body (Description, Scope, Findings…): an optional one is added in its place '
      'when first written, and removed when its text is empty.';
  @override
  final invocation = 'tickify section <ID> "<Section>" ("<text>" | --file <path>)';

  @override
  Future<int> run() async {
    final c = await ctx();
    final rest = argResults!.rest;
    final file = argResults!['file'] as String?;
    if (rest.length != (file == null ? 3 : 2)) {
      usageException('section takes an issue ID, the section\'s name, and its text or --file');
    }
    final given = rest[0], section = rest[1];
    final String text;
    if (file == null) {
      text = rest[2];
    } else if (file == '-') {
      text = await stdin.transform(utf8.decoder).join();
    } else {
      final f = File(file);
      if (!f.existsSync()) throw CliError('NOT_FOUND', 'no file $file', Exit.notFound);
      text = f.readAsStringSync();
    }
    final (ws, id) = await c.loadIssue(given);
    _issue(ws, id);
    return runEdit(c, ws, SetSection(id, section, text), (after, plan) {
      final has = after.issue(id)!.note.sections.any((s) => s.name == section);
      return ({'id': id, 'section': section, 'present': has}, '$id ## $section ${has ? 'written' : 'removed'}');
    });
  }
}

/// `tickify claim <ID>` and `tickify release <ID>`.
class ClaimCommand extends TickifyCommand {
  /// Creates `claim` or, with [release], `release`.
  ClaimCommand({this.release = false});

  /// Whether this is `release`.
  final bool release;

  @override
  String get name => release ? 'release' : 'claim';
  @override
  String get description => release ? 'Remove the claim on an issue.' : 'Claim an issue for your session.';
  @override
  String get invocation => 'tickify $name <ID>';

  @override
  Future<int> run() async {
    final c = await ctx();
    final [given] = _args(this, 1, '$name takes one issue ID');
    final (ws, id) = await c.loadIssue(given);
    _issue(ws, id);
    return runEdit(c, ws, release ? ReleaseIssue(id) : ClaimIssue(id), (after, plan) {
      final cl = after.issue(id)!.claim;
      return (
        {'id': id, 'claimed_by': cl?.by, 'claimed_at': cl?.atRaw},
        cl == null ? '$id released' : '$id claimed by ${cl.by} at ${cl.atRaw}',
      );
    });
  }
}

/// `tickify next`.
class NextCommand extends TickifyCommand {
  /// Creates the command.
  NextCommand() {
    argParser
      ..addOption('project', help: 'Project ID.')
      ..addOption(
        'pod',
        help:
            'Pod key: its issues in no project first, then each of its projects in turn ($noPodKey: those in no pod).',
      )
      ..addOption('milestone', help: 'Only this milestone of --project (default: milestones in order).')
      ..addFlag('claim', negatable: false, help: 'Claim it in the same call.');
  }

  @override
  final name = 'next';
  @override
  final description = 'The first ready issue in work order (PRD AG-3); with --claim, claim it.';
  @override
  final invocation = 'tickify next (--project P-KEY-### [--milestone M1] | --pod KEY) [--claim]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final a = argResults!;
    final projectId = a['project'] as String?, podKey = a['pod'] as String?;
    if ((projectId == null) == (podKey == null)) usageException('give --project or --pod');
    if (podKey != null && a['milestone'] != null) usageException('--milestone goes with --project');
    Future<Workspace> load() =>
        projectId == null ? c.loadFor(pods: {podKey!}, bodies: false) : c.loadFor(projects: {projectId}, bodies: false);
    var ws = await load();
    for (var attempt = 0; attempt < 10; attempt++) {
      final Issue? i;
      if (projectId != null) {
        final project = ws.project(projectId) ?? (throw CliError('NOT_FOUND', 'no project $projectId', Exit.notFound));
        i = nextIssue(ws, project, milestone: a['milestone'] as String?, now: c.clock.now());
      } else {
        final pod = ws.pod(podKey!) ?? (throw CliError('NOT_FOUND', 'no pod $podKey', Exit.notFound));
        i = nextIssueInPod(ws, pod, now: c.clock.now());
      }
      if (i == null) {
        c.ok(null, 'nothing ready in ${projectId ?? podKey}${a['milestone'] == null ? '' : ' ${a['milestone']}'}');
        return Exit.ok;
      }
      if (!(a['claim'] as bool) || c.dryRun) {
        if (c.dryRun && (a['claim'] as bool)) return runEdit(c, ws, ClaimIssue(i.id), (w, p) => ({}, ''));
        c.ok(issueSummary(ws, i, c.clock.now()), '${i.id} ${i.title}\n${i.path}');
        return Exit.ok;
      }
      final r = await apply(c.fs, ws, ClaimIssue(i.id), c.actor, clock: c.clock);
      switch (r) {
        case Applied(:final workspace):
          final claimed = workspace.issue(i.id)!;
          c.ok({
            ...issueSummary(workspace, claimed, c.clock.now()),
            'claimed_at': claimed.claim?.atRaw,
          }, '${i.id} ${i.title}\n${i.path}\nclaimed by ${claimed.claim?.by}');
          return Exit.ok;
        case Conflict() || Rejected(problem: Problem(code: 'rule-claimed' || 'contention')):
          ws = await load(); // someone else got it first: look again
        case Rejected(:final problem):
          throw CliError.fromProblem(problem);
      }
    }
    throw CliError('CONTENTION', 'could not claim an issue after 10 tries', Exit.conflict);
  }
}

/// The write commands.
List<TickifyCommand> writeCommands() => [
  NewCommand(),
  SetCommand(),
  MoveCommand(),
  LogCommand(),
  CheckCommand(),
  AddCriterionCommand(),
  SectionCommand(),
  ClaimCommand(),
  ClaimCommand(release: true),
  NextCommand(),
];

import 'package:tickify_core/tickify_core.dart';

import 'cli.dart';
import 'write_commands.dart';

/// `tickify doc …`: documents with a status and versions (FORMAT.md F-39, F-40): those in a library (the workspace's
/// or a team's) or a project. A document is named by its path (`.md` may be left off) or its name: `tickify doc status
/// "Security Standards" "In Review"`, `tickify doc new-version Orbit/_Library/Spec --major`. Agents draft; only a
/// person sets a final status.
class DocCommand extends TickifyCommand {
  /// Creates the command and its subcommands.
  DocCommand() {
    addSubcommand(_ListDocs());
    addSubcommand(_NewDoc());
    addSubcommand(_SetStatus());
    addSubcommand(_NewVersion());
  }

  @override
  final name = 'doc';
  @override
  final description = 'Documents (libraries, projects): list them, make one, set a status, make a new version.';
}

/// The document with a status that [arg] names in [ws]: a path (with or without `.md`), else a name that resolves to one.
Note _doc(Workspace ws, String arg) {
  final a = arg.trim().replaceAll('\\', '/').replaceAll(RegExp(r'^\./|/+$'), '');
  Note? found;
  for (final path in [a, '$a.md']) {
    found ??= ws.notes[path];
  }
  if (found == null) {
    switch (ws.resolver.resolve(a)) {
      case Resolved(:final path):
        found = ws.notes[path];
      case Ambiguous(:final candidates):
        throw CliError(
          'AMBIGUOUS',
          '"$arg" names more than one note: ${candidates.join(', ')}; use a path',
          Exit.usage,
        );
      case Unresolved():
        break;
    }
  }
  if (found == null) throw CliError('NOT_FOUND', 'no document "$arg"', Exit.notFound);
  if (documentWorkflow(ws, found) == null) {
    throw CliError(
      'NOT_REVIEWABLE',
      '${found.path} is not in a library or a project (only those documents have a status and versions)',
      Exit.refused,
      path: found.path,
    );
  }
  return found;
}

/// A document as JSON: where it is, whose (a team's key; null for the workspace's Library), its status, version, and
/// its place among its versions.
Map<String, Object?> docJson(Workspace ws, Note n) {
  final workflow = documentWorkflow(ws, n)!;
  final status = documentStatus(workflow, n);
  return {
    'path': n.path,
    'name': n.path.split('/').last.replaceFirst(RegExp(r'\.md$'), ''),
    'team': workflow.team?.key,
    'status': status,
    'final': workflow.finalStatuses.contains(status),
    'version': documentVersion(n),
    'supersedes': supersededPath(ws, n),
    'superseded_by': supersededDocuments(ws)[n.path]?.path,
  };
}

List<String> _rest(TickifyCommand cmd, int n, String usage) {
  final rest = cmd.argResults!.rest;
  if (rest.length != n) cmd.usageException(usage);
  return rest;
}

class _ListDocs extends TickifyCommand {
  _ListDocs() {
    argParser
      ..addOption('team', help: 'Only this team\'s: its Library and its projects\' (its key).')
      ..addOption('project', help: 'Only this project\'s (its ID).')
      ..addFlag('library', negatable: false, help: 'Only the workspace Library\'s.')
      ..addOption('status', help: 'Only those in this status.')
      ..addFlag('latest', negatable: false, help: 'Leave out superseded versions.');
  }

  @override
  final name = 'list';
  @override
  final description = 'List documents: status, version, path; superseded ones say by what.';
  @override
  final invocation = 'tickify doc list [--team <KEY> | --library] [--project <P-ID>] [--status <status>] [--latest]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final teamKey = argResults!['team'] as String?, projectId = argResults!['project'] as String?;
    final status = argResults!['status'] as String?;
    if (teamKey != null && ws.team(teamKey) == null) throw CliError('NOT_FOUND', 'no team $teamKey', Exit.notFound);
    final project = projectId == null ? null : ws.project(projectId);
    if (projectId != null && project == null) throw CliError('NOT_FOUND', 'no project $projectId', Exit.notFound);
    final superseded = supersededDocuments(ws);
    final onlyLibrary = argResults!['library'] as bool;
    if (onlyLibrary && teamKey != null) usageException('list takes --team or --library, not both');
    final docs = [
      for (final n in reviewableDocuments(ws))
        if (documentWorkflow(ws, n) case final w?)
          if ((teamKey == null || w.team?.key == teamKey) &&
              (!onlyLibrary || w.team == null) &&
              (project == null || n.path.startsWith('${project.folder}/')) &&
              (status == null || documentStatus(w, n) == status) &&
              !(argResults!['latest'] as bool && superseded.containsKey(n.path)))
            n,
    ]..sort((a, b) => a.path.compareTo(b.path));
    final rows = [for (final n in docs) docJson(ws, n)];
    final width = rows.fold(0, (w, r) => (r['status']! as String).length > w ? (r['status']! as String).length : w);
    final lines = [
      for (final r in rows)
        '${(r['status']! as String).padRight(width)}  ${(r['version']! as String).padRight(5)}  '
            '${(r['path']! as String).replaceFirst(RegExp(r'\.md$'), '')}'
            '${r['superseded_by'] == null ? '' : '  (superseded by ${documentVersion(ws.notes[r['superseded_by']]!)})'}',
    ];
    c.ok(rows, lines.isEmpty ? '(none)' : lines.join('\n'));
    return Exit.ok;
  }
}

class _NewDoc extends TickifyCommand {
  _NewDoc() {
    argParser
      ..addOption('team', help: 'The team whose Library it goes in (its key).')
      ..addOption('project', help: 'The project whose Resources it goes in (its ID).')
      ..addFlag('library', negatable: false, help: 'In the workspace\'s Library.')
      ..addOption('folder', help: 'A folder inside the Library it goes in (with --team or --library).')
      ..addOption('template', help: 'A document template of the team, by name (Templates/Documents/<name>).');
  }

  @override
  final name = 'new';
  @override
  final description = 'Make a document: `# <title>` in <title>.md, in its first status (Draft) at version 1.0.';
  @override
  final invocation =
      'tickify doc new "<title>" (--team <KEY> | --project <P-ID> | --library) [--folder <path>] [--template <name>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [title] = _rest(this, 1, 'new takes the document\'s title');
    final teamKey = argResults!['team'] as String?, projectId = argResults!['project'] as String?;
    final inLibrary = argResults!['library'] as bool;
    final sub = (argResults!['folder'] as String?)?.trim().replaceAll('\\', '/').replaceAll(RegExp(r'^/+|/+$'), '');
    if ([teamKey != null, projectId != null, inLibrary].where((x) => x).length != 1) {
      usageException('new takes one of --team, --project or --library');
    }
    final templateName = argResults!['template'] as String?;
    if (sub != null && projectId != null) usageException('--folder is for a library (--team or --library)');
    if (templateName != null && inLibrary) {
      usageException('--template takes a team\'s template: use --team or --project');
    }
    String folder;
    Team? team;
    if (projectId != null) {
      final p = ws.project(projectId) ?? (throw CliError('NOT_FOUND', 'no project $projectId', Exit.notFound));
      folder = '${p.folder}/Resources';
      team = ws.team(p.teamKey)!;
    } else if (teamKey != null) {
      team = ws.team(teamKey) ?? (throw CliError('NOT_FOUND', 'no team $teamKey', Exit.notFound));
      folder = teamLibrary(team);
    } else {
      folder = libraryFolder;
    }
    if (sub != null && sub.isNotEmpty) {
      if (sub.split('/').contains('..')) usageException('--folder is a folder inside the library');
      folder = '$folder/$sub';
      if (!ws.hasFolder(folder)) throw CliError('NOT_FOUND', 'no folder $folder', Exit.notFound);
    }
    final template = templateName == null ? null : '${team!.folder}/Templates/Documents/$templateName.md';
    final edit = CreateDocument(folder, title, template: template);
    return runEdit(c, ws, edit, (after, plan) {
      final path = plan.changes.whereType<Create>().first.path;
      return (docJson(after, after.notes[path]!), path);
    });
  }
}

class _SetStatus extends TickifyCommand {
  @override
  final name = 'status';
  @override
  final description = 'Set a document\'s status. Agents may not set a final one, nor change one that is final.';
  @override
  final invocation = 'tickify doc status <document> <status>';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what, status] = _rest(this, 2, 'status takes the document and its new status');
    final n = _doc(ws, what);
    return runEdit(c, ws, SetDocumentStatus(n.path, status), (after, plan) {
      final d = docJson(after, after.notes[n.path]!);
      return (d, '${n.path}: ${d['status']}${d['final'] == true ? ' (final)' : ''}');
    });
  }
}

class _NewVersion extends TickifyCommand {
  _NewVersion() {
    argParser.addFlag('major', negatable: false, help: 'A major revision (1.3 → 2.0); default minor (1.3 → 1.4).');
  }

  @override
  final name = 'new-version';
  @override
  final description =
      'Make a new version of a final document: it keeps the name, as a Draft; the one before is renamed '
      '"<name> <version>" and links to it follow.';
  @override
  final invocation = 'tickify doc new-version <document> [--major]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what] = _rest(this, 1, 'new-version takes the document');
    final n = _doc(ws, what);
    final edit = NewDocumentVersion(n.path, major: argResults!['major'] as bool);
    return runEdit(c, ws, edit, (after, plan) {
      final d = docJson(after, after.notes[n.path]!);
      final old = d['supersedes'] as String?;
      return (d, '${n.path}: version ${d['version']} (${d['status']}); $old keeps version ${documentVersion(n)}');
    });
  }
}

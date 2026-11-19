import 'package:tickify_core/tickify_core.dart';

import 'cli.dart';
import 'write_commands.dart';

/// `tickify library …`: the workspace's own documents, in folders (format/v1.md F-37), with `--team <KEY>` that team's
/// (`<Team>/_Library`), or with `--project <P-ID>` that project's (`<project>/_Library`). Paths are inside the library (the prefix and `.md` may be left off): `tickify library
/// new "Plan" --in Notes`, `tickify library mv Notes/Plan Archive`; a full path (`_Library/…`, `Orbit/_Library/…`)
/// names another library, so `mv` moves between them.
class LibraryCommand extends TickifyCommand {
  /// Creates the command and its subcommands.
  LibraryCommand() {
    addSubcommand(_ListLibrary());
    addSubcommand(_NewDocument());
    addSubcommand(_NewFolder());
    addSubcommand(_MoveEntry());
    addSubcommand(_RenameEntry());
    addSubcommand(_TrashEntry());
    addSubcommand(_MoveResources());
  }

  @override
  final name = 'library';
  @override
  final description =
      'Libraries: the workspace\'s own documents in folders (_Library/), a team\'s with --team (<Team>/_Library/), '
      'or a project\'s with --project (<project>/_Library/). List, make, move, rename, trash.';
}

/// A `tickify library` subcommand: it works on the workspace's Library, with `--team` on that team's, or with
/// `--project` on that project's.
abstract class _LibraryCommand extends TickifyCommand {
  _LibraryCommand() {
    argParser
      ..addOption('team', help: 'Work in this team\'s Library (<Team>/_Library) instead (its key).')
      ..addOption('project', help: 'Work in this project\'s Library (<project>/_Library) instead (its ID).');
  }

  /// The library this command works in: `_Library`, the team's, or the project's.
  String root(Workspace ws) => _ownerLibrary(this, ws) ?? libraryFolder;
}

/// The Library of the `--team` or `--project` [cmd] names (never both), or null for neither.
String? _ownerLibrary(TickifyCommand cmd, Workspace ws) {
  final teamKey = cmd.argResults!['team'] as String?, projectId = cmd.argResults!['project'] as String?;
  if (teamKey != null && projectId != null) cmd.usageException('give --team or --project, not both');
  if (projectId != null) {
    final project = ws.project(projectId) ?? (throw CliError('NOT_FOUND', 'no project $projectId', Exit.notFound));
    return projectLibrary(project);
  }
  if (teamKey == null) return null;
  final team = ws.team(teamKey) ?? (throw CliError('NOT_FOUND', 'no team $teamKey', Exit.notFound));
  return teamLibrary(team);
}

/// The workspace path for [arg], a path inside the library [root] (default the workspace's): [root] itself for `""`,
/// `.` or `/`. A full path into any library (`_Library/…`, `<Team>/_Library/…`, `<project>/_Library/…`) stays as it
/// is.
String libraryPathOf(String arg, {String root = libraryFolder}) {
  var a = arg.trim().replaceAll('\\', '/');
  while (a.startsWith('./')) {
    a = a.substring(2);
  }
  a = a.replaceAll(RegExp(r'^/+|/+$'), '');
  if (a.isEmpty || a == '.') return root;
  return libraryRootOf(a) != null ? a : '$root/$a';
}

/// The library document or folder [arg] names in [ws] (a document may be named without `.md`).
({String path, bool folder}) _entry(Workspace ws, String arg, String root) {
  final path = libraryPathOf(arg, root: root);
  if (isLibraryRoot(path) || ws.hasFolder(path)) return (path: path, folder: true);
  for (final doc in [path, '$path.md']) {
    if (ws.notes.containsKey(doc)) return (path: doc, folder: false);
  }
  throw CliError('NOT_FOUND', 'nothing at $path in the library', Exit.notFound);
}

/// The library folder [arg] names in [ws] (the library [root] itself for none).
String _folder(Workspace ws, String? arg, String root) {
  final path = libraryPathOf(arg ?? '', root: root);
  if (isLibraryRoot(path) || ws.hasFolder(path)) return path;
  throw CliError('NOT_FOUND', 'no folder $path in the library', Exit.notFound);
}

/// [cmd]'s arguments, exactly [n] of them.
List<String> _rest(TickifyCommand cmd, int n, String usage) {
  final rest = cmd.argResults!.rest;
  if (rest.length != n) cmd.usageException(usage);
  return rest;
}

/// What an edit made or moved to, for printing: a new document, a moved document or folder, else the deepest new
/// folder (parents made on the way come first).
String? _madePath(Plan plan) {
  final ch = plan.changes;
  return ch.whereType<Create>().map((c) => c.path).firstOrNull ??
      ch.whereType<Move>().map((c) => c.path).firstOrNull ??
      ch.whereType<MoveFolder>().map((c) => c.path).firstOrNull ??
      ch.whereType<MakeFolder>().map((c) => c.path).lastOrNull;
}

class _ListLibrary extends _LibraryCommand {
  @override
  final name = 'list';
  @override
  final description = 'Show the library\'s tree (or one folder\'s): folders first, then documents.';
  @override
  final invocation = 'tickify library list [folder] [--team <KEY> | --project <P-ID>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final rest = argResults!.rest;
    if (rest.length > 1) usageException('list takes at most one folder');
    final at = _folder(ws, rest.firstOrNull, root(ws));
    LibraryEntry? find(LibraryEntry e) {
      if (e.path == at) return e;
      for (final child in e.children.where((x) => x.folder)) {
        final f = find(child);
        if (f != null) return f;
      }
      return null;
    }

    final top = find(libraryTree(ws, root: libraryRootOf(at)!))!;
    Map<String, Object?> json(LibraryEntry e) => {
      'path': e.path,
      'name': e.name,
      'folder': e.folder,
      if (e.folder) 'children': [for (final x in e.children) json(x)],
    };
    final lines = <String>[];
    void text(LibraryEntry e, int depth) {
      for (final x in e.children) {
        lines.add('${'  ' * depth}${x.folder ? '${x.name}/' : x.name}');
        if (x.folder) text(x, depth + 1);
      }
    }

    text(top, 0);
    c.ok(json(top), lines.isEmpty ? '(empty)' : lines.join('\n'));
    return Exit.ok;
  }
}

class _NewDocument extends _LibraryCommand {
  _NewDocument() {
    argParser.addOption('in', help: 'The library folder it goes in (default: the top).');
  }

  @override
  final name = 'new';
  @override
  final description = 'Make a document: `# <title>` in <title>.md, a Draft at version 1.0.';
  @override
  final invocation = 'tickify library new "<title>" [--in <folder>] [--team <KEY> | --project <P-ID>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [title] = _rest(this, 1, 'new takes the document\'s title');
    final edit = CreateDocument(_folder(ws, argResults!['in'] as String?, root(ws)), title);
    return runEdit(c, ws, edit, (after, plan) {
      final path = _madePath(plan);
      return ({'path': path}, '$path');
    });
  }
}

class _NewFolder extends _LibraryCommand {
  _NewFolder() {
    argParser.addOption('in', help: 'The library folder it goes in (default: the top).');
  }

  @override
  final name = 'mkdir';
  @override
  final description = 'Make a folder (it stays, even empty).';
  @override
  final invocation = 'tickify library mkdir <name> [--in <folder>] [--team <KEY> | --project <P-ID>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [folderName] = _rest(this, 1, 'mkdir takes the folder\'s name');
    final edit = CreateFolder(_folder(ws, argResults!['in'] as String?, root(ws)), folderName);
    return runEdit(c, ws, edit, (after, plan) {
      final path = _madePath(plan);
      return ({'path': path}, '$path/');
    });
  }
}

class _MoveEntry extends _LibraryCommand {
  @override
  final name = 'mv';
  @override
  final description =
      'Move a document or folder into another folder (`.` for the top, a full path for another library); links to '
      'it follow.';
  @override
  final invocation = 'tickify library mv <path> <folder> [--team <KEY> | --project <P-ID>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what, into] = _rest(this, 2, 'mv takes what to move and the folder it goes in');
    final from = _entry(ws, what, root(ws));
    final edit = MoveToFolder(from.path, _folder(ws, into, root(ws)));
    return runEdit(c, ws, edit, (after, plan) {
      final to = _madePath(plan);
      return ({'from': from.path, 'to': to}, '${from.path} → $to');
    });
  }
}

class _RenameEntry extends _LibraryCommand {
  @override
  final name = 'rename';
  @override
  final description = 'Rename a document (its # title too) or a folder; links to it follow.';
  @override
  final invocation = 'tickify library rename <path> <new name> [--team <KEY> | --project <P-ID>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what, to] = _rest(this, 2, 'rename takes what to rename and its new name');
    final e = _entry(ws, what, root(ws));
    if (isLibraryRoot(e.path)) throw CliError('REFUSED', 'a library itself is not renamed', Exit.refused);
    final Edit edit = e.folder ? RenameFolder(e.path, to) : RenameDocument(e.path, to);
    return runEdit(c, ws, edit, (after, plan) {
      final path = _madePath(plan);
      return ({'from': e.path, 'to': path}, '${e.path} → $path');
    });
  }
}

class _TrashEntry extends _LibraryCommand {
  @override
  final name = 'rm';
  @override
  final description = 'Move a document or folder (with everything in it) to .trash/, where it can be put back.';
  @override
  final invocation = 'tickify library rm <path> [--team <KEY> | --project <P-ID>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what] = _rest(this, 1, 'rm takes what to move to the trash');
    final e = _entry(ws, what, root(ws));
    if (isLibraryRoot(e.path)) throw CliError('REFUSED', 'a library itself is not trashed', Exit.refused);
    final Edit edit = e.folder ? DeleteFolder(e.path) : DeleteDocument(e.path);
    return runEdit(c, ws, edit, (after, plan) {
      final to = _madePath(plan);
      return ({'path': e.path, 'trash': to}, '${e.path} → $to');
    });
  }
}

class _MoveResources extends TickifyCommand {
  _MoveResources() {
    argParser
      ..addOption('team', help: 'The team (its key).')
      ..addOption('project', help: 'The project (its ID).');
  }

  @override
  final name = 'move-resources';
  @override
  final description =
      'Move everything in a team\'s or project\'s old Resources/ into its Library (folders and all); links follow. '
      'Nothing moves when the Library has something of the same name.';
  @override
  final invocation = 'tickify library move-resources (--team <KEY> | --project <P-ID>)';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    _rest(this, 0, 'move-resources takes only --team or --project');
    final to = _ownerLibrary(this, ws) ?? usageException('give --team <KEY> or --project <P-ID>');
    final teamKey = argResults!['team'] as String?, projectId = argResults!['project'] as String?;
    final owner = projectId ?? teamKey!;
    final from = '${to.substring(0, to.length - libraryFolder.length)}Resources';
    return runEdit(c, ws, MoveResourcesToLibrary(owner), (after, plan) {
      final moved = plan.changes.whereType<Move>().length + plan.changes.whereType<MoveFolder>().length;
      return ({'from': from, 'to': to, 'moved': moved}, '$from → $to');
    });
  }
}

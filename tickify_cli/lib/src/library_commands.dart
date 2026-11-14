import 'package:tickify_core/tickify_core.dart';

import 'cli.dart';
import 'write_commands.dart';

/// `tickify library …`: the workspace's own documents, in folders (FORMAT.md F-37). Paths are inside `_Library/`
/// (the prefix and `.md` may be left off): `tickify library new "Plan" --in Notes`, `tickify library mv Notes/Plan
/// Archive`.
class LibraryCommand extends TickifyCommand {
  /// Creates the command and its subcommands.
  LibraryCommand() {
    addSubcommand(_ListLibrary());
    addSubcommand(_NewDocument());
    addSubcommand(_NewFolder());
    addSubcommand(_MoveEntry());
    addSubcommand(_RenameEntry());
    addSubcommand(_TrashEntry());
  }

  @override
  final name = 'library';
  @override
  final description =
      'The Library: the workspace\'s own documents in folders (_Library/). List, make, move, rename, '
      'trash.';
}

/// The workspace path for [arg], a path inside the Library: `_Library` itself for `""`, `.` or `/`.
String libraryPathOf(String arg) {
  var a = arg.trim().replaceAll('\\', '/');
  while (a.startsWith('./')) {
    a = a.substring(2);
  }
  a = a.replaceAll(RegExp(r'^/+|/+$'), '');
  if (a.isEmpty || a == '.' || a == libraryFolder) return libraryFolder;
  return a.startsWith('$libraryFolder/') ? a : '$libraryFolder/$a';
}

/// The Library document or folder [arg] names in [ws] (a document may be named without `.md`).
({String path, bool folder}) _entry(Workspace ws, String arg) {
  final path = libraryPathOf(arg);
  if (path == libraryFolder || ws.hasFolder(path)) return (path: path, folder: true);
  for (final doc in [path, '$path.md']) {
    if (ws.notes.containsKey(doc)) return (path: doc, folder: false);
  }
  throw CliError('NOT_FOUND', 'nothing at $path in the Library', Exit.notFound);
}

/// The Library folder [arg] names in [ws] (the Library itself for none).
String _folder(Workspace ws, String? arg) {
  final path = libraryPathOf(arg ?? '');
  if (path == libraryFolder || ws.hasFolder(path)) return path;
  throw CliError('NOT_FOUND', 'no folder $path in the Library', Exit.notFound);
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

class _ListLibrary extends TickifyCommand {
  @override
  final name = 'list';
  @override
  final description = 'Show the Library\'s tree (or one folder\'s): folders first, then documents.';
  @override
  final invocation = 'tickify library list [folder]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final rest = argResults!.rest;
    if (rest.length > 1) usageException('list takes at most one folder');
    final at = _folder(ws, rest.firstOrNull);
    LibraryEntry? find(LibraryEntry e) {
      if (e.path == at) return e;
      for (final child in e.children.where((x) => x.folder)) {
        final f = find(child);
        if (f != null) return f;
      }
      return null;
    }

    final root = find(libraryTree(ws))!;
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

    text(root, 0);
    c.ok(json(root), lines.isEmpty ? '(empty)' : lines.join('\n'));
    return Exit.ok;
  }
}

class _NewDocument extends TickifyCommand {
  _NewDocument() {
    argParser.addOption('in', help: 'The Library folder it goes in (default: the top).');
  }

  @override
  final name = 'new';
  @override
  final description = 'Make a document: `# <title>` in <title>.md.';
  @override
  final invocation = 'tickify library new "<title>" [--in <folder>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [title] = _rest(this, 1, 'new takes the document\'s title');
    final edit = CreateDocument(_folder(ws, argResults!['in'] as String?), title);
    return runEdit(c, ws, edit, (after, plan) {
      final path = _madePath(plan);
      return ({'path': path}, '$path');
    });
  }
}

class _NewFolder extends TickifyCommand {
  _NewFolder() {
    argParser.addOption('in', help: 'The Library folder it goes in (default: the top).');
  }

  @override
  final name = 'mkdir';
  @override
  final description = 'Make a folder (it stays, even empty).';
  @override
  final invocation = 'tickify library mkdir <name> [--in <folder>]';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [folderName] = _rest(this, 1, 'mkdir takes the folder\'s name');
    final edit = CreateFolder(_folder(ws, argResults!['in'] as String?), folderName);
    return runEdit(c, ws, edit, (after, plan) {
      final path = _madePath(plan);
      return ({'path': path}, '$path/');
    });
  }
}

class _MoveEntry extends TickifyCommand {
  @override
  final name = 'mv';
  @override
  final description = 'Move a document or folder into another folder (`.` for the top); links to it follow.';
  @override
  final invocation = 'tickify library mv <path> <folder>';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what, into] = _rest(this, 2, 'mv takes what to move and the folder it goes in');
    final from = _entry(ws, what);
    final edit = MoveToFolder(from.path, _folder(ws, into));
    return runEdit(c, ws, edit, (after, plan) {
      final to = _madePath(plan);
      return ({'from': from.path, 'to': to}, '${from.path} → $to');
    });
  }
}

class _RenameEntry extends TickifyCommand {
  @override
  final name = 'rename';
  @override
  final description = 'Rename a document (its # title too) or a folder; links to it follow.';
  @override
  final invocation = 'tickify library rename <path> <new name>';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what, to] = _rest(this, 2, 'rename takes what to rename and its new name');
    final e = _entry(ws, what);
    if (e.path == libraryFolder) throw CliError('REFUSED', 'the Library itself is not renamed', Exit.refused);
    final Edit edit = e.folder ? RenameFolder(e.path, to) : RenameDocument(e.path, to);
    return runEdit(c, ws, edit, (after, plan) {
      final path = _madePath(plan);
      return ({'from': e.path, 'to': path}, '${e.path} → $path');
    });
  }
}

class _TrashEntry extends TickifyCommand {
  @override
  final name = 'rm';
  @override
  final description = 'Move a document or folder (with everything in it) to .trash/, where it can be put back.';
  @override
  final invocation = 'tickify library rm <path>';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.load();
    final [what] = _rest(this, 1, 'rm takes what to move to the trash');
    final e = _entry(ws, what);
    if (e.path == libraryFolder) throw CliError('REFUSED', 'the Library itself is not trashed', Exit.refused);
    final Edit edit = e.folder ? DeleteFolder(e.path) : DeleteDocument(e.path);
    return runEdit(c, ws, edit, (after, plan) {
      final to = _madePath(plan);
      return ({'path': e.path, 'trash': to}, '${e.path} → $to');
    });
  }
}

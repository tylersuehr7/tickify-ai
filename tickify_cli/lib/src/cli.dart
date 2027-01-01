import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import 'doc_commands.dart';
import 'library_commands.dart';
import 'read_commands.dart';
import 'write_commands.dart';

/// CLI version.
const cliVersion = '0.1.0';

/// The commit this executable was built from: `tool/build-cli` passes `-Dcommit=<short hash>`, with `+dirty` when
/// the tree had changes that were not committed. Empty when run from source.
const cliCommit = String.fromEnvironment('commit');

/// What `tickify version` prints: the version, the commit when the build recorded one, and the format.
String versionLine({String commit = cliCommit}) =>
    'tickify $cliVersion${commit.isEmpty ? '' : ' $commit'} (format $formatVersion)';

/// What `tickify version --json` gives: `commit` is there only when the build recorded one.
Map<String, Object?> versionData({String commit = cliCommit}) => {
  'cli': cliVersion,
  if (commit.isNotEmpty) 'commit': commit,
  'format': formatVersion,
};

/// Exit codes (TDP TD-16).
abstract final class Exit {
  /// Success.
  static const ok = 0;

  /// Bad arguments.
  static const usage = 1;

  /// An issue, project or note doesn't exist.
  static const notFound = 2;

  /// A rule or validation refused the change.
  static const refused = 3;

  /// Another writer changed the same thing.
  static const conflict = 4;

  /// No workspace, not writable, or a newer format.
  static const workspace = 5;
}

/// A failure to report: a TDP §4.2 error code, a message, and the exit code.
final class CliError implements Exception {
  /// Creates an error.
  CliError(this.code, this.message, this.exit, {this.path, this.details});

  /// `NOT_FOUND`, `RULE_FORBIDDEN_STATUS`, …
  final String code;

  /// One line for people.
  final String message;

  /// The process exit code.
  final int exit;

  /// The file concerned, if any.
  final String? path;

  /// Extra JSON data (a conflict's values).
  final Map<String, Object?>? details;

  /// The CLI error for a core [Problem] (rule refusals, validation, contention).
  factory CliError.fromProblem(Problem pr) {
    final code = pr.code.toUpperCase().replaceAll('-', '_');
    final exit = switch (pr.code) {
      'not-found' => Exit.notFound,
      'contention' => Exit.conflict,
      _ => Exit.refused,
    };
    return CliError(code, pr.message, exit, path: pr.path.isEmpty ? null : pr.path);
  }
}

/// Everything a command needs: the workspace, who it acts as, the clock, and how to print.
final class Ctx {
  Ctx._(this.root, this.fs, this.actor, this.clock, this.json, this.dryRun, this._out, this.fullLoad);

  /// `TICKIFY_FULL_LOAD=1`: ignore scopes (to compare scoped and full answers).
  final bool fullLoad;

  /// Absolute workspace root.
  final String root;

  /// The workspace's files.
  final VaultFs fs;

  /// Who edits are made as (TD-15).
  final Actor actor;

  /// Time.
  final Clock clock;

  /// `--json`.
  final bool json;

  /// `--dry-run`.
  final bool dryRun;

  final IOSink _out;

  /// Loads the whole workspace.
  Future<Workspace> load() => loadWorkspace(fs);

  /// Loads only what a command needs (TD-9); see `loadScoped`.
  Future<Workspace> loadFor({
    Set<String> issues = const {},
    Set<String> projects = const {},
    Set<String> pods = const {},
    bool bodies = true,
    bool everyIssue = false,
  }) => fullLoad
      ? load()
      : loadScoped(fs, issues: issues, projects: projects, pods: pods, bodies: bodies, everyIssue: everyIssue);

  /// Loads what a command on the issue [id] needs, and gives the ID the issue has now: [id], or its new one when
  /// [id] is one it had before it changed pods (F-12 keeps it as an alias), so an old ID still works.
  /// [and] are other issues the command names, by their IDs or old ones; [everyIssue] is for what points at it
  /// from anywhere. One load: `loadScoped` finds whose an old ID was and loads that issue as if it were named.
  Future<(Workspace, String)> loadIssue(String id, {Set<String> and = const {}, bool everyIssue = false}) async {
    final ws = await loadFor(issues: {id, ...and}, everyIssue: everyIssue);
    return (ws, ws.issue(id)?.id ?? ws.index.resolveIssue(id)?.id ?? id);
  }

  /// Prints [data] in the JSON envelope, or [text] for people.
  void ok(Object? data, String text) {
    if (json) {
      _out.writeln(jsonEncode({'v': 1, 'ok': true, 'data': data}));
    } else if (text.isNotEmpty) {
      _out.writeln(text);
    }
  }
}

/// Finds the workspace root: [flag], else `TICKIFY_WORKSPACE`, else the nearest folder at or above [cwd] whose
/// `README.md` has `type: workspace`.
String? findWorkspace(String cwd, Map<String, String> env, String? flag) {
  bool isWorkspace(String dir) {
    final f = File(p.join(dir, 'README.md'));
    return f.existsSync() && parseNote('README.md', f.readAsStringSync()).kind == NoteKind.workspaceReadme;
  }

  for (final explicit in [flag, env['TICKIFY_WORKSPACE']]) {
    if (explicit != null && explicit.isNotEmpty) return isWorkspace(p.absolute(explicit)) ? p.absolute(explicit) : null;
  }
  var dir = p.absolute(cwd);
  while (true) {
    if (isWorkspace(dir)) return dir;
    final parent = p.dirname(dir);
    if (parent == dir) return null;
    dir = parent;
  }
}

/// The actor (TD-15): `--as <member>` is that human; otherwise an agent with `--session`, else `TICKIFY_SESSION`,
/// else `cli-<yyyymmdd-hhmm>`. The agent's name is `TICKIFY_AGENT` or `agent`.
Actor resolveActor(String? as, String? session, Map<String, String> env, Clock clock) {
  if (as != null && as.isNotEmpty) return Human(as);
  final s = session ?? env['TICKIFY_SESSION'];
  final stamp = clock.isoNow().substring(0, 16).replaceAll(RegExp('[-:]'), '').replaceAll('T', '-');
  return Agent(env['TICKIFY_AGENT'] ?? 'agent', s == null || s.isEmpty ? 'cli-$stamp' : s);
}

/// A `tickify` command; [run] returns the exit code.
abstract class TickifyCommand extends Command<int> {
  /// The shared context, built from the global options.
  Future<Ctx> ctx() => (runner! as _Runner).context(globalResults!);
}

class _Runner extends CommandRunner<int> {
  _Runner(this.env, this.cwd, this.out, this.clock)
    : super('tickify', 'Work a TickifyAI board from the command line.') {
    argParser
      ..addOption('workspace', help: 'Workspace root (default: \$TICKIFY_WORKSPACE, or found from the current folder).')
      ..addFlag('json', negatable: false, help: 'Print a JSON envelope: {"v":1,"ok":…}.')
      ..addFlag('dry-run', negatable: false, help: 'Show what would change; write nothing.')
      ..addOption('as', help: 'Act as this human member (default: an agent).')
      ..addOption('session', help: 'Agent session ID (default: \$TICKIFY_SESSION, or generated).');
  }

  final Map<String, String> env;
  final String cwd;
  final IOSink out;
  final Clock clock;

  Future<Ctx> context(ArgResults g) async {
    final root = findWorkspace(cwd, env, g['workspace'] as String?);
    if (root == null) {
      throw CliError(
        'NO_WORKSPACE',
        'no TickifyAI workspace here (a README.md with type: workspace); use --workspace',
        Exit.workspace,
      );
    }
    final actor = resolveActor(g['as'] as String?, g['session'] as String?, env, clock);
    return Ctx._(
      root,
      LocalFs(root),
      actor,
      clock,
      g['json'] as bool,
      g['dry-run'] as bool,
      out,
      env['TICKIFY_FULL_LOAD'] == '1',
    );
  }
}

/// Runs `tickify` with [args] and returns the exit code. [registerCommands] adds the commands (defaults to all).
Future<int> runCli(
  List<String> args, {
  IOSink? out,
  IOSink? err,
  Map<String, String>? env,
  String? cwd,
  Clock? clock,
}) async {
  final o = out ?? stdout, e = err ?? stderr;
  final runner = _Runner(env ?? Platform.environment, cwd ?? Directory.current.path, o, clock ?? Clock.system());
  for (final c in commands()) {
    runner.addCommand(c);
  }
  args = protectRemovals(args);
  final json = args.contains('--json');
  void fail(CliError x) {
    if (json) {
      o.writeln(
        jsonEncode({
          'v': 1,
          'ok': false,
          'error': {'code': x.code, 'message': x.message, 'path': ?x.path, ...?x.details},
        }),
      );
    } else {
      e.writeln('tickify: ${x.code}: ${x.message}${x.path == null ? '' : ' (${x.path})'}');
    }
  }

  try {
    return await runner.run(args) ?? Exit.ok;
  } on UsageException catch (x) {
    fail(CliError('USAGE', x.message, Exit.usage));
    if (!json) e.writeln(x.usage);
    return Exit.usage;
  } on CliError catch (x) {
    fail(x);
    return x.exit;
  } on UsageError catch (x) {
    fail(CliError('USAGE', x.message, Exit.usage));
    return Exit.usage;
  }
}

/// Every command.
List<Command<int>> commands() => [
  VersionCommand(),
  InfoCommand(),
  ListCommand(),
  ShowCommand(),
  LintCommand(),
  ...writeCommands(),
  DocCommand(),
  LibraryCommand(),
  MigrateCommand(),
  GuideCommand(),
];

/// `tickify guide`: how agents work in a workspace (F-39).
class GuideCommand extends TickifyCommand {
  /// Creates the command.
  GuideCommand() {
    argParser.addFlag('write', negatable: false, help: 'Write it to AGENTS.md: made, or its block brought up to date.');
  }

  @override
  final name = 'guide';
  @override
  final description =
      'Print the guide for agents: how to work in a TickifyAI workspace. With --write, put it in the '
      'workspace\'s AGENTS.md (what you wrote there outside its block stays).';
  @override
  final invocation = 'tickify guide [--write]';

  @override
  Future<int> run() async {
    final r = runner! as _Runner;
    if (!(argResults!['write'] as bool)) {
      // No workspace needed: the guide says nothing about any one of them.
      if (globalResults!['json'] as bool) {
        r.out.writeln(
          jsonEncode({
            'v': 1,
            'ok': true,
            'data': {'version': agentGuideVersion, 'text': agentGuideBlock()},
          }),
        );
      } else {
        r.out.writeln(agentGuideBlock());
      }
      return Exit.ok;
    }
    final c = await ctx();
    final ws = await c.load();
    if (c.dryRun) {
      final planned = plan(ws, const WriteAgentGuide(), c.actor, c.clock);
      if (planned is Rejected) throw CliError.fromProblem(planned.problem);
      final diff = planDiff(ws, (planned as Planned).plan);
      c.ok({'dry_run': true, 'path': agentGuidePath, 'diff': diff}, diff.isEmpty ? 'no change' : diff.trimRight());
      return Exit.ok;
    }
    switch (await apply(c.fs, ws, const WriteAgentGuide(), c.actor, clock: c.clock)) {
      case Applied(:final plan):
        c.ok({
          'path': agentGuidePath,
          'version': agentGuideVersion,
          'changed': plan.changes.isNotEmpty,
        }, plan.changes.isEmpty ? '$agentGuidePath is up to date' : '$agentGuidePath written');
        return Exit.ok;
      case Conflict(:final path):
        throw CliError('CONFLICT', '$path changed while it was written; run it again', Exit.conflict, path: path);
      case Rejected(:final problem):
        throw CliError.fromProblem(problem);
    }
  }
}

/// `tickify version`.
class VersionCommand extends TickifyCommand {
  @override
  final name = 'version';
  @override
  final description =
      'Print the CLI version, the commit it was built from, and the workspace format it reads and writes.';

  @override
  Future<int> run() async {
    final json = globalResults!['json'] as bool;
    final r = runner! as _Runner;
    if (json) {
      r.out.writeln(jsonEncode({'v': 1, 'ok': true, 'data': versionData()}));
    } else {
      r.out.writeln(versionLine());
    }
    return Exit.ok;
  }
}

/// `tickify info`: the workspace found and who commands act as.
class InfoCommand extends TickifyCommand {
  @override
  final name = 'info';
  @override
  final description = 'Show the workspace root, whether it is writable, and who edits are made as.';

  @override
  Future<int> run() async {
    final c = await ctx();
    final ws = await c.loadFor();
    final a = c.actor;
    final actor = switch (a) {
      Human(:final member) => {'kind': 'human', 'name': member},
      Agent(:final name, :final session) => {'kind': 'agent', 'name': name, 'session': session},
    };
    c.ok(
      {
        'root': c.root,
        'title': ws.info.title,
        'writable': ws.info.writable,
        'reason': ws.info.notWritableReason,
        'actor': actor,
      },
      'workspace: ${c.root}${ws.info.title == null ? '' : ' (${ws.info.title})'}\n'
      'writable:  ${ws.info.writable ? 'yes' : 'no: ${ws.info.notWritableReason}'}\n'
      'acting as: ${a is Agent ? '${a.name}, session ${a.session}' : (a as Human).member}',
    );
    return Exit.ok;
  }
}

/// Marks `-item` in `set <ID> <key> -item` so the option parser doesn't read it as a flag: it becomes
/// [removalMark] + item, which `set` treats as a removal.
List<String> protectRemovals(List<String> args) {
  const valued = {'--workspace', '--as', '--session'};
  final at = args.indexOf('set');
  if (at < 0) return args;
  final out = List.of(args);
  var positional = 0;
  for (var i = at + 1; i < out.length; i++) {
    final a = out[i];
    if (a.startsWith('--')) {
      if (valued.contains(a)) i++;
      continue;
    }
    positional++;
    if (positional == 3 && a.startsWith('-') && a.length > 1) out[i] = '$removalMark${a.substring(1)}';
  }
  return out;
}

/// Prefix [protectRemovals] puts on a `-item` value.
const removalMark = 'tickify-remove:';

/// `tickify migrate`: a format 1 workspace converted to format 2 (format/CHANGELOG.md).
class MigrateCommand extends TickifyCommand {
  /// Creates the command.
  MigrateCommand() {
    argParser
      ..addOption('to', help: 'The folder the converted copy goes in (default: <workspace>-v2).')
      ..addFlag('in-place', negatable: false, help: 'Convert the workspace itself, with no copy.');
  }

  @override
  final name = 'migrate';
  @override
  final description =
      'Convert a format 1 workspace to format 2: by default into a copy beside it, leaving the original as it is.';
  @override
  final invocation = 'tickify migrate [--to <folder> | --in-place] [--dry-run]';

  @override
  Future<int> run() async {
    final r = runner! as _Runner, g = globalResults!;
    final json = g['json'] as bool, dry = g['dry-run'] as bool;
    final inPlace = argResults!['in-place'] as bool, to = argResults!['to'] as String?;
    if (inPlace && to != null) throw UsageError('give --to or --in-place, not both');
    final root = findWorkspace(r.cwd, r.env, g['workspace'] as String?);
    if (root == null) {
      throw CliError('NO_WORKSPACE', 'no TickifyAI workspace here; use --workspace', Exit.workspace);
    }
    final target = inPlace ? root : p.absolute(r.cwd, to ?? '$root-v2');
    final Migration m;
    try {
      m = dry
          ? planConversion(root, now: r.clock.now())
          : convertWorkspace(root, to: inPlace ? null : target, now: r.clock.now()).migration;
    } on MigrationError catch (e) {
      throw CliError('NOT_CONVERTIBLE', e.message, Exit.refused);
    }
    final data = {
      'workspace': target,
      'dry_run': dry,
      'moved': m.moves.length,
      'changed': m.texts.length,
      'report': m.report,
    };
    if (json) {
      r.out.writeln(jsonEncode({'v': 1, 'ok': true, 'data': data}));
    } else {
      r.out.writeln('${dry ? 'Would convert' : 'Converted'} to format 2: $target');
      r.out.writeln('${m.moves.length} files moved, ${m.texts.length} changed');
      for (final line in m.report) {
        r.out.writeln('- $line');
      }
    }
    return Exit.ok;
  }
}

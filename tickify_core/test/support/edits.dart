// Decoding edits from JSON and applying plans to an in-memory file map, for workspace goldens.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

/// An [Edit] from JSON: `{"type": "SetProperty", "issue": …, …}`.
Edit decodeEdit(Map<String, Object?> j) => switch (j['type']) {
  'SetProperty' => SetProperty(j['issue']! as String, j['key']! as String, j['value']),
  'AddToList' => AddToList(j['issue']! as String, j['key']! as String, j['item']! as String),
  'RemoveFromList' => RemoveFromList(j['issue']! as String, j['key']! as String, j['item']! as String),
  'ToggleCriterion' => ToggleCriterion(j['issue']! as String, j['index']! as int, j['checked']! as bool),
  'AddCriterion' => AddCriterion(j['issue']! as String, j['text']! as String),
  'SetSection' => SetSection(j['issue']! as String, j['section']! as String, j['text']! as String),
  'AppendLog' => AppendLog(j['issue']! as String, j['text']! as String),
  'ClaimIssue' => ClaimIssue(j['issue']! as String),
  'ReleaseIssue' => ReleaseIssue(j['issue']! as String),
  'SetTitle' => SetTitle(j['issue']! as String, j['title']! as String),
  'MoveIssue' => MoveIssue(
    j['issue']! as String,
    toProject: j['toProject'] as String?,
    milestone: j['milestone'] as String?,
    parent: j['parent'] as String?,
  ),
  'CreateIssue' => CreateIssue(
    j['team']! as String,
    j['title']! as String,
    project: j['project'] as String?,
    fields: (j['fields'] as Map<String, Object?>?) ?? const {},
  ),
  'CreateTeam' => CreateTeam(
    j['key']! as String,
    j['name']! as String,
    members: ((j['members'] as List?) ?? const []).cast<String>(),
    agents: ((j['agents'] as List?) ?? const []).cast<String>(),
    labels: ((j['labels'] as List?) ?? const []).cast<String>(),
  ),
  'CreateProject' => CreateProject(
    j['team']! as String,
    j['title']! as String,
    status: j['status'] as String?,
    targetDate: j['targetDate'] as String?,
  ),
  'CreateDocument' => CreateDocument(
    j['folder']! as String,
    j['title']! as String,
    body: j['body'] as String?,
    template: j['template'] as String?,
  ),
  'CreateTemplate' => CreateTemplate(j['team']! as String, j['kind']! as String, name: j['name'] as String?),
  'DeleteTemplate' => DeleteTemplate(j['path']! as String),
  'RenameTemplate' => RenameTemplate(j['path']! as String, j['name']! as String),
  'WriteBody' => WriteBody(j['path']! as String, j['body']! as String, baseHash: j['baseHash'] as String?),
  'SetProjectProperty' => SetProjectProperty(j['project']! as String, j['key']! as String, j['value']),
  'SetMilestoneProperty' => SetMilestoneProperty(
    j['project']! as String,
    j['milestone']! as String,
    j['key']! as String,
    j['value'],
  ),
  'CreateMilestone' => CreateMilestone(
    j['project']! as String,
    j['name']! as String,
    status: j['status'] as String?,
    targetDate: j['targetDate'] as String?,
  ),
  'RenameMilestone' => RenameMilestone(j['project']! as String, j['milestone']! as String, j['name']! as String),
  'SetTeamList' => SetTeamList(
    j['team']! as String,
    j['key']! as String,
    (j['values']! as List).cast<String>(),
    renames: ((j['renames'] as Map?) ?? const {}).cast<String, String>(),
  ),
  'InitWorkspace' => InitWorkspace(j['title']! as String),
  'CreateFolder' => CreateFolder(j['parent']! as String, j['name']! as String),
  'RenameDocument' => RenameDocument(j['path']! as String, j['name']! as String),
  'DeleteDocument' => DeleteDocument(j['path']! as String),
  'SetDocumentStatus' => SetDocumentStatus(j['path']! as String, j['status']! as String),
  'NewDocumentVersion' => NewDocumentVersion(j['path']! as String, major: (j['major'] as bool?) ?? false),
  'RenameFolder' => RenameFolder(j['path']! as String, j['name']! as String),
  'DeleteFolder' => DeleteFolder(j['path']! as String),
  'MoveToFolder' => MoveToFolder(j['path']! as String, j['folder']! as String),
  'MoveResourcesToLibrary' => MoveResourcesToLibrary(j['team']! as String),
  'RepairBoard' => RepairBoard(j['project']! as String),
  'CreateRecurringIssue' => CreateRecurringIssue(j['path']! as String, j['day']! as String),
  'SetRecurring' => SetRecurring(j['path']! as String, j['key']! as String, j['value'] as String?),
  'Batch' => Batch([for (final e in (j['edits']! as List).cast<Map<String, Object?>>()) decodeEdit(e)]),
  _ => decodeMore(j),
};

/// Hook for edit types added later (rename, move, create).
Edit Function(Map<String, Object?> j) decodeMore = (j) => throw ArgumentError('unknown edit ${j['type']}');

/// An [Actor] from JSON: `{"human": "Tyler"}` or `{"agent": "claude", "session": "s1"}`.
Actor decodeActor(Map<String, Object?>? j) => j == null || j['human'] != null
    ? Human((j?['human'] as String?) ?? 'Tyler')
    : Agent(j['agent']! as String, j['session']! as String);

/// Applies [plan]'s changes to [files] (checking base hashes), returning the new map.
Map<String, String> applyInMemory(Map<String, String> files, List<FileChange> changes) {
  final out = Map.of(files);
  for (final c in changes) {
    switch (c) {
      case Patch(:final path, :final baseHash, :final text):
        expect(hashText(out[path] ?? ''), baseHash, reason: 'base hash of $path');
        out[path] = text;
      case Create(:final path, :final text):
        expect(out.containsKey(path), isFalse, reason: '$path exists');
        out[path] = text;
      case Move(:final from, :final path):
        out[path] = out.remove(from)!;
      case Delete(:final path, :final baseHash):
        expect(hashText(out[path] ?? ''), baseHash, reason: 'base hash of $path');
        out.remove(path);
      // A file map has no empty folders: making one changes nothing in it; removing one needs it empty.
      case MakeFolder():
        break;
      case RemoveFolder(:final path):
        expect(out.keys.where((k) => k.startsWith('$path/')), isEmpty, reason: '$path is empty');
      case MoveFolder(:final from, :final path):
        for (final k in out.keys.where((k) => k.startsWith('$from/')).toList()) {
          out['$path${k.substring(from.length)}'] = out.remove(k)!;
        }
    }
  }
  return out;
}

/// Runs every case under test/goldens/[name] against the vault-v1 fixture, plus the case's own `files` (path → text)
/// and empty `folders`, when its edit.json has them.
void editGoldens(String name) {
  final fixture = '${Directory.current.path}/../fixtures/vault-v1';
  final root = Directory('test/goldens/$name');
  final cases = root.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path));
  late Map<String, String> fixtureFiles;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    fixtureFiles = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });
  group('goldens/$name', () {
    for (final dir in cases) {
      test(dir.path.split('/').last, () {
        final j = jsonDecode(File('${dir.path}/edit.json').readAsStringSync()) as Map<String, Object?>;
        final files = {...fixtureFiles, ...((j['files'] as Map?) ?? const {}).cast<String, String>()};
        final ws = buildWorkspace(files, folders: ((j['folders'] as List?) ?? const []).cast<String>().toSet());
        final clock = Clock.fixed(DateTime.parse(j['now']! as String), offset: const Duration(hours: -5));
        final result = plan(
          ws,
          decodeEdit(j['edit']! as Map<String, Object?>),
          decodeActor(j['actor'] as Map<String, Object?>?),
          clock,
        );
        if (j['expect'] != null) {
          expect(result, isA<Rejected>().having((r) => r.problem.code, 'code', j['expect']));
          return;
        }
        expect(result, isA<Planned>(), reason: result is Rejected ? '${result.problem}' : null);
        final p = (result as Planned).plan;
        final after = applyInMemory(files, p.changes);
        final changed = {
          for (final e in after.entries)
            if (files[e.key] != e.value) e.key: e.value,
        };
        final afterDir = Directory('${dir.path}/after');
        if (Platform.environment['UPDATE_GOLDENS'] == '1') {
          if (afterDir.existsSync()) afterDir.deleteSync(recursive: true);
          changed.forEach(
            (path, text) => File('${afterDir.path}/$path')
              ..parent.createSync(recursive: true)
              ..writeAsStringSync(text),
          );
        }
        final expected = {
          for (final f in afterDir.existsSync() ? afterDir.listSync(recursive: true).whereType<File>() : <File>[])
            f.path.substring(afterDir.path.length + 1): f.readAsStringSync(),
        };
        expect(changed.keys.toSet(), expected.keys.toSet(), reason: 'changed files');
        for (final path in expected.keys) {
          expect(changed[path], expected[path], reason: path);
        }
        // The inverse restores every original byte.
        final restored = applyInMemory(after, p.inverse.changes);
        expect(restored, files);
      });
    }
  });
}

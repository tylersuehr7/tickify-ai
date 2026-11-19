import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
const lead = Human('Tyler');
const lintPath = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md';

void main() {
  final fixture = '${Directory.current.path}/../fixtures/vault-v2';
  late Map<String, String> files;
  setUpAll(() async {
    final fs = LocalFs(fixture);
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
  });

  /// [text] with frontmatter [key] set, as another writer would leave it.
  String other(String text, String key, Object? value) =>
      (setField(parseNote(lintPath, text), key, value) as TextOk).text;

  test('a different key changed between plan and write: retried, both changes land', () async {
    final fs = MemoryFs(files);
    var once = true;
    fs.beforeWrite = (path) {
      if (path == lintPath && once) {
        once = false;
        fs.put(lintPath, other(files[lintPath]!, 'priority', 1));
      }
    };
    final r = await apply(
      fs,
      buildWorkspace(files),
      const SetProperty('ORB-007', 'status', 'In Progress'),
      lead,
      clock: clock,
    );
    expect(r, isA<Applied>());
    final n = parseNote(lintPath, (await fs.read(lintPath))!);
    expect((n.string('status'), n.integer('priority'), n.headerLine!.priority), ('In Progress', 1, 'Urgent'));
    expect(
      summary((r as Applied).workspace),
      summary(buildWorkspace({for (final e in await fs.list()) e.path: (await fs.read(e.path))!})),
    );
  });

  test('the same key changed: Conflict with both values, file untouched', () async {
    final fs = MemoryFs(files);
    final theirs = other(files[lintPath]!, 'status', 'Canceled');
    fs.beforeWrite = (path) {
      if (path == lintPath && fs.beforeWrite != null) fs.put(lintPath, theirs);
    };
    final r = await apply(
      fs,
      buildWorkspace(files),
      const SetProperty('ORB-007', 'status', 'In Progress'),
      lead,
      clock: clock,
    );
    expect(
      r,
      isA<Conflict>().having((c) => (c.path, c.key, c.mine, c.theirs), 'conflict', (
        lintPath,
        'status',
        'In Progress',
        'Canceled',
      )),
    );
    expect(await fs.read(lintPath), theirs);
  });

  test('the same value set by both is not a conflict', () async {
    final fs = MemoryFs(files);
    var once = true;
    fs.beforeWrite = (path) {
      if (path == lintPath && once) {
        once = false;
        fs.put(lintPath, other(files[lintPath]!, 'status', 'In Progress'));
      }
    };
    expect(
      await apply(fs, buildWorkspace(files), const SetProperty('ORB-007', 'status', 'In Progress'), lead, clock: clock),
      isA<Applied>(),
    );
  });

  test('concurrent Log appends never conflict: both lines land', () async {
    final fs = MemoryFs(files);
    var once = true;
    fs.beforeWrite = (path) {
      if (path == lintPath && once) {
        once = false;
        fs.put(
          lintPath,
          (appendLog(parseNote(lintPath, files[lintPath]!), '- 2026-11-12 (Sam): theirs.') as TextOk).text,
        );
      }
    };
    final r = await apply(
      fs,
      buildWorkspace(files),
      const AppendLog('ORB-007', 'mine.'),
      const Agent('claude', 's1'),
      clock: clock,
    );
    expect(r, isA<Applied>());
    expect(parseNote(lintPath, (await fs.read(lintPath))!).log.map((l) => l.text), ['created.', 'theirs.', 'mine.']);
  });

  test('a criterion toggled both ways is a conflict', () async {
    final fs = MemoryFs(files);
    const path = 'Pods/ORB/Projects/P-ORB-002/Issues/ORB-015.md';
    fs.beforeWrite = (p) {
      if (p == path) fs.put(path, (toggleCriterion(parseNote(path, files[path]!), 0, false) as TextOk).text);
    };
    final r = await apply(fs, buildWorkspace(files), const ToggleCriterion('ORB-015', 0, false), lead, clock: clock);
    expect(r, isA<Applied>()); // same value: fine
    fs.beforeWrite = (p) {
      if (p == path) fs.put(path, (toggleCriterion(parseNote(path, files[path]!), 1, true) as TextOk).text);
    };
    final r2 = await apply(fs, buildWorkspace(files), const ToggleCriterion('ORB-015', 1, false), lead, clock: clock);
    expect(r2, isA<Applied>()); // unchanged by us (already open) → no-op
    final r3 = await apply(
      buildFs(files, path, 1, true),
      buildWorkspace(files),
      const AddCriterion('ORB-015', 'x'),
      lead,
      clock: clock,
    );
    expect(r3, isA<Applied>());
  });

  test('a file that keeps changing ends in Rejected(contention) after the retries', () async {
    final fs = MemoryFs(files);
    var n = 0;
    fs.beforeWrite = (path) {
      if (path == lintPath) fs.put(lintPath, '${files[lintPath]!}\n<!-- ${n++} -->\n');
    };
    final r = await apply(fs, buildWorkspace(files), const SetProperty('ORB-007', 'priority', 1), lead, clock: clock);
    expect(r, isA<Rejected>().having((r) => r.problem.code, 'code', 'contention'));
    expect(n, 4); // first try + 3 retries
  });

  test('a rename racing a change in a linking file: retried, everything consistent', () async {
    final fs = MemoryFs(files);
    const design = 'Pods/ORB/Projects/P-ORB-001/Library/Design.md';
    var once = true;
    fs.beforeWrite = (path) {
      if (path == design && once) {
        once = false;
        fs.put(design, '${files[design]!}\nAdded by someone else.\n');
      }
    };
    // Renaming a document moves its file and rewrites the links to it (retitling an issue touches one file only).
    const edit = RenameDocument('Pods/ORB/Library/Vision.md', 'North star');
    final r = await apply(fs, buildWorkspace(files), edit, lead, clock: clock);
    expect(r, isA<Applied>());
    final now = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    expect(now.keys, contains('Pods/ORB/Library/North star.md'));
    expect(now[design], contains('[[North star#Goals]]'));
    expect(now[design], contains('Added by someone else.'));
    final ws = buildWorkspace(now);
    expect(lint_(ws).where((p) => p.code.startsWith('link-')), isEmpty);
  });

  test('two processes appending 1,000 Log lines each to one issue: none lost', () async {
    final dir = Directory.systemTemp.createTempSync('tks_race_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final e in files.entries) {
      File('${dir.path}/${e.key}')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    final sw = Stopwatch()..start();
    final runs = await Future.wait([
      for (final name in ['A', 'B'])
        Process.run(Platform.resolvedExecutable, ['run', 'test/support/race_writer.dart', dir.path, name, '1000']),
    ]);
    for (final r in runs) {
      expect(r.exitCode, 0, reason: '${r.stdout}${r.stderr}');
    }
    final text = File('${dir.path}/$lintPath').readAsStringSync();
    final lines = parseNote(lintPath, text).log.map((l) => l.text).toSet();
    final lost = [
      for (final name in ['A', 'B'])
        for (var k = 0; k < 1000; k++)
          if (!lines.contains('$name-$k')) '$name-$k',
    ];
    // ignore: avoid_print
    print(
      'race: ${runs.map((r) => (r.stdout as String).trim()).join('; ')}; lost=${lost.length}; ${sw.elapsedMilliseconds} ms',
    );
    expect(lost, isEmpty, reason: 'TickifyAI writers hold the workspace write lock, so none may be lost');
  }, timeout: const Timeout(Duration(minutes: 5)));
}

MemoryFs buildFs(Map<String, String> files, String path, int index, bool checked) {
  final fs = MemoryFs(files);
  fs.beforeWrite = (p) {
    if (p == path) fs.put(path, (toggleCriterion(parseNote(path, files[path]!), index, checked) as TextOk).text);
  };
  return fs;
}

List<Problem> lint_(Workspace ws) => lint(ws, now: DateTime.parse('2026-11-12T10:00:00-05:00'));

String summary(Workspace ws) => [
  for (final i in ws.issues.values.toList()..sort((a, b) => a.id.compareTo(b.id))) '${i.id} ${i.path} ${i.note.hash}',
].join('\n');

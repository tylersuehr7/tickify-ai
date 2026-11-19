import 'dart:io';

import 'package:test/test.dart';

import 'support/run.dart';

/// `tickify doc`: documents with a status from the command line (format/v1.md F-39, F-40), on a copy of the fixture. Agents
/// draft and make versions; only a person makes a document final.
void main() {
  late String ws;
  setUp(() => ws = fixtureCopy());
  tearDown(() => Directory(ws).deleteSync(recursive: true));
  Object? data(Run r) => envelope(r)['data'];
  Map<String, Object?> error(Run r) => envelope(r)['error']! as Map<String, Object?>;
  const agent = {'TICKIFY_SESSION': 'tai-m9-1', 'TICKIFY_AGENT': 'claude'};
  Future<Run> doc(List<String> args, {bool human = false}) => tickify(
    [
      'doc',
      ...args,
      if (human) ...['--as', 'Tyler'],
      '--json',
    ],
    cwd: ws,
    env: agent,
  );

  test('list: every document with its status and version; filters by team, project, status', () async {
    var r = await doc(['list']);
    expect(r.exit, 0, reason: r.out);
    final rows = (data(r)! as List).cast<Map<String, Object?>>();
    expect(rows.map((d) => d['path']), [
      'Orbit/Projects/P-ORB-001 Engine/_Library/Design.md',
      'Orbit/_Library/Vision.md',
    ]);
    expect(rows.last, {
      'path': 'Orbit/_Library/Vision.md',
      'name': 'Vision',
      'team': 'ORB',
      'status': 'Draft',
      'final': false,
      'version': '1.0',
      'supersedes': null,
      'superseded_by': null,
    });
    r = await doc(['list', '--project', 'P-ORB-001']);
    expect((data(r)! as List).length, 1);
    r = await doc(['list', '--status', 'Approved']);
    expect(data(r), isEmpty);
    r = await doc(['list', '--team', 'NOPE']);
    expect(r.exit, 2);
    final text = await tickify(['doc', 'list'], cwd: ws);
    expect(text.out.trim().split('\n').last, 'Draft  1.0    Orbit/_Library/Vision');
  });

  test('an agent drafts, a person approves, an agent makes the new version; agents never decide', () async {
    // An agent makes a document: a Draft at 1.0, in the team's Library.
    var r = await doc(['new', 'Security Standards', '--team', 'ORB']);
    expect(r.exit, 0, reason: r.out);
    const path = 'Orbit/_Library/Security Standards.md';
    expect((data(r)! as Map)['path'], path);
    expect(File('$ws/$path').readAsStringSync(), startsWith('---\nstatus: Draft\nversion: "1.0"\n'));

    // Agents may not make it final.
    r = await doc(['status', 'Security Standards', 'Approved']);
    expect(r.exit, 3);
    expect(error(r)['code'], 'RULE_FORBIDDEN_STATUS');
    // A new version comes once it is final.
    r = await doc(['new-version', 'Security Standards']);
    expect(r.exit, 3);
    expect(error(r)['code'], 'DOCUMENT_NOT_FINAL');

    // A person approves it (by path, without .md).
    r = await doc(['status', 'Orbit/_Library/Security Standards', 'Approved'], human: true);
    expect(r.exit, 0, reason: r.out);
    expect((data(r)! as Map)['final'], isTrue);
    // ...and an agent can't reopen it.
    r = await doc(['status', 'Security Standards', 'Draft']);
    expect(error(r)['code'], 'RULE_FORBIDDEN_STATUS');

    // The agent makes the next version: it keeps the name; 1.0 is kept under its versioned name.
    r = await doc(['new-version', 'Security Standards', '--major']);
    expect(r.exit, 0, reason: r.out);
    expect(data(r), containsPair('version', '2.0'));
    expect(data(r), containsPair('status', 'Draft'));
    expect(data(r), containsPair('supersedes', 'Orbit/_Library/Security Standards 1.0.md'));
    expect(File('$ws/Orbit/_Library/Security Standards 1.0.md').readAsStringSync(), contains('status: Approved'));

    // The list says which is superseded, and --latest leaves it out.
    final text = await tickify(['doc', 'list', '--team', 'ORB'], cwd: ws);
    expect(text.out, contains('Approved  1.0    Orbit/_Library/Security Standards 1.0  (superseded by 2.0)'));
    r = await doc(['list', '--latest']);
    expect((data(r)! as List).map((d) => (d as Map)['path']), isNot(contains(contains('1.0'))));

    // A superseded version stays as it was decided.
    r = await doc(['status', 'Security Standards 1.0', 'Rejected'], human: true);
    expect(error(r)['code'], 'DOCUMENT_SUPERSEDED');
  });

  test('a dry run writes nothing; documents outside libraries and projects, and unknown names, are refused', () async {
    File('$ws/Orbit/_Library/Vision.md').writeAsStringSync(
      File('$ws/Orbit/_Library/Vision.md')
          .readAsStringSync()
          .replaceFirst('  - North Star\n', '  - North Star\nstatus: Approved\n'),
    );
    final before = File('$ws/Orbit/_Library/Vision.md').readAsStringSync();
    var r = await tickify(['doc', 'new-version', 'Vision', '--dry-run'], cwd: ws, env: agent);
    expect(r.exit, 0, reason: r.err);
    expect(r.out, contains('Vision 1.0'));
    expect(File('$ws/Orbit/_Library/Vision.md').readAsStringSync(), before);
    expect(File('$ws/Orbit/_Library/Vision 1.0.md').existsSync(), isFalse);

    File('$ws/Stray.md').writeAsStringSync('# Stray\n');
    r = await doc(['status', 'Stray', 'Draft'], human: true);
    expect(error(r)['code'], 'NOT_REVIEWABLE');
    r = await doc(['status', 'Nothing here', 'Draft'], human: true);
    expect(r.exit, 2);
  });

  test(
    'libraries: new --library, --team, --project (each with --folder), statuses, list --library; usage checked',
    () async {
      Directory('$ws/_Library/Notes').createSync(recursive: true);
      var r = await doc(['new', 'Reading list', '--library', '--folder', 'Notes']);
      expect(r.exit, 0, reason: r.out);
      const path = '_Library/Notes/Reading list.md';
      expect(data(r), containsPair('path', path));
      expect(data(r), containsPair('team', null));
      expect(File('$ws/$path').readAsStringSync(), startsWith('---\nstatus: Draft\nversion: "1.0"\n'));
      r = await doc(['status', '_Library/Notes/Reading list', 'Approved'], human: true);
      expect(r.exit, 0, reason: r.out);
      expect((data(r)! as Map)['final'], isTrue);
      r = await doc(['list', '--library']);
      expect((data(r)! as List).map((d) => (d as Map)['path']), [path]);
      r = await doc(['list', '--team', 'ORB']);
      expect((data(r)! as List).map((d) => (d as Map)['path']), isNot(contains(path)));
      // A team's: into its Library, a folder there too.
      Directory('$ws/Orbit/_Library/Specs').createSync(recursive: true);
      r = await doc(['new', 'Engine', '--team', 'ORB', '--folder', 'Specs']);
      expect(data(r), containsPair('path', 'Orbit/_Library/Specs/Engine.md'));
      expect(data(r), containsPair('team', 'ORB'));
      // A project's: into its Library (never its old Resources/), a folder there too.
      const lib = 'Orbit/Projects/P-ORB-001 Engine/_Library';
      r = await doc(['new', 'Cache', '--project', 'P-ORB-001']);
      expect(r.exit, 0, reason: r.out);
      expect(data(r), containsPair('path', '$lib/Cache.md'));
      expect(data(r), containsPair('team', 'ORB'));
      Directory('$ws/$lib/Specs').createSync(recursive: true);
      r = await doc(['new', 'API', '--project', 'P-ORB-001', '--folder', 'Specs']);
      expect(data(r), containsPair('path', '$lib/Specs/API.md'));
      expect(File('$ws/$lib/Specs/API.md').readAsStringSync(), startsWith('---\nstatus: Draft\nversion: "1.0"\n'));
      expect((await doc(['new', 'X', '--project', 'P-ORB-001', '--folder', 'Nope'])).exit, 2);
      for (final args in [
        ['new', 'X'],
        ['new', 'X', '--library', '--team', 'ORB'],
        ['new', 'X', '--project', 'P-ORB-001', '--team', 'ORB'],
        ['new', 'X', '--library', '--template', 'Spec'],
        ['list', '--library', '--team', 'ORB'],
      ]) {
        expect((await doc(args)).exit, 1, reason: '$args');
      }
      expect((await doc(['new', 'X', '--library', '--folder', 'Nope'])).exit, 2);
    },
  );
}

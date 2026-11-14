import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_cli/src/library_commands.dart';

import 'support/run.dart';

/// `tickify library`: the Library from the command line (FORMAT.md F-37), on a copy of the fixture.
void main() {
  late String ws;
  setUp(() => ws = fixtureCopy());
  tearDown(() => Directory(ws).deleteSync(recursive: true));
  Map<String, Object?> data(Run r) => (envelope(r)['data'] as Map<String, Object?>?) ?? {};
  Map<String, Object?> error(Run r) => envelope(r)['error']! as Map<String, Object?>;
  const agent = {'TICKIFY_SESSION': 'tai-m9-1', 'TICKIFY_AGENT': 'claude'};
  Future<Run> lib(List<String> args) => tickify(['library', ...args, '--json'], cwd: ws, env: agent);

  test('paths are inside the Library: the prefix and .md may be left off', () {
    expect(libraryPathOf(''), '_Library');
    expect(libraryPathOf('./'), '_Library');
    expect(libraryPathOf('Notes/Plan'), '_Library/Notes/Plan');
    expect(libraryPathOf('_Library/Notes/'), '_Library/Notes');
  });

  test('mkdir, new, list, mv, rename, rm; links follow; the trash keeps what was removed', () async {
    var r = await lib(['list']);
    expect(r.exit, 0, reason: r.out);
    expect(data(r)['children'], isEmpty);

    r = await lib(['mkdir', 'Notes']);
    expect(data(r), {'path': '_Library/Notes'});
    await lib(['mkdir', 'Archive']);
    r = await lib(['new', 'Plan', '--in', 'Notes']);
    expect(data(r), {'path': '_Library/Notes/Plan.md'});
    expect(File('$ws/_Library/Notes/Plan.md').readAsStringSync(), contains('# Plan'));
    await lib(['new', 'Index']);
    File('$ws/_Library/Index.md').writeAsStringSync('# Index\n\nSee [[Notes/Plan]].\n');

    final text = await tickify(['library', 'list'], cwd: ws);
    expect(text.out.trim(), 'Archive/\nNotes/\n  Plan\nIndex');

    r = await lib(['mv', 'Notes/Plan', 'Archive']);
    expect(data(r), {'from': '_Library/Notes/Plan.md', 'to': '_Library/Archive/Plan.md'});
    expect(File('$ws/_Library/Index.md').readAsStringSync(), contains('Archive/Plan'));

    r = await lib(['rename', 'Archive/Plan', 'Roadmap']);
    expect(data(r)['to'], '_Library/Archive/Roadmap.md');
    expect(File('$ws/_Library/Archive/Roadmap.md').readAsStringSync(), contains('# Roadmap'));
    r = await lib(['rename', 'Archive', 'Old']);
    expect(data(r)['to'], '_Library/Old');

    r = await lib(['rm', 'Old']);
    expect(r.exit, 0, reason: r.out);
    expect(Directory('$ws/_Library/Old').existsSync(), isFalse);
    expect(data(r)['trash'], startsWith('.trash/'));
    expect(File('$ws/${data(r)['trash']}/Roadmap.md').existsSync(), isTrue);

    // Dry run writes nothing; a wrong path and a taken name are refused, saying why.
    r = await tickify(['library', 'rm', 'Index', '--dry-run'], cwd: ws);
    expect(File('$ws/_Library/Index.md').existsSync(), isTrue);
    r = await lib(['mv', 'Nope', '.']);
    expect((r.exit, error(r)['code']), (2, 'NOT_FOUND'));
    r = await lib(['new', 'index']);
    expect(r.exit, 3, reason: jsonEncode(envelope(r)));
    expect((await lib(['rm', '.'])).exit, 3);
  });
}

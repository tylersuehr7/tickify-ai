import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

const files = {
  'README.md': '---\ntype: workspace\n---\n',
  'A/README.md': 'team\r\nwith CRLF\r\n',
  'A/Projects/P-A-001 X/Board.base': 'views: []\n',
  'A/Projects/P-A-001 X/Issues/A-001 Ünïcode títle.md': 'héllo · wörld\n',
  // Attachments: listed, never parsed (F-4).
  'notes.txt': 'not a note',
  'A/Resources/diagram.png': 'png',
  // Excluded by F-4.
  '.obsidian/app.json': '{}',
  '.trash/old.md': 'gone',
  '.git/HEAD.md': 'x',
  'A/.hidden/x.md': 'x',
  'A/Projects/P-A-001 X/Issues/.tickify-tmp-A-001 Ünïcode títle.md': 'half',
};
const expectedListing = [
  'A/Projects/P-A-001 X/Board.base',
  'A/Projects/P-A-001 X/Issues/A-001 Ünïcode títle.md',
  'A/README.md',
  'A/Resources/diagram.png',
  'README.md',
  'notes.txt',
];

/// The VaultFs contract, run against every implementation.
void contract(String name, Future<VaultFs> Function(Map<String, String> files) make) {
  group(name, () {
    test('lists notes, boards and attachments, sorted, workspace-relative with /', () async {
      final fs = await make(files);
      final listed = await fs.list();
      expect(listed.map((e) => e.path), expectedListing);
      expect(listed.firstWhere((e) => e.path == 'A/README.md').size, 17);
    });
    test('reads exact text, including CRLF and non-ASCII', () async {
      final fs = await make(files);
      expect(await fs.read('A/README.md'), 'team\r\nwith CRLF\r\n');
      expect(await fs.read('A/Projects/P-A-001 X/Issues/A-001 Ünïcode títle.md'), 'héllo · wörld\n');
    });
    test('reading a missing file gives null', () async {
      expect(await (await make(files)).read('nope/missing.md'), isNull);
    });

    const path = 'A/README.md';
    test('writeAtomic: written when the base hash matches', () async {
      final fs = await make(files);
      final r = await fs.writeAtomic(path, 'new\n', baseHash: hashText(files[path]!));
      expect(r, isA<Written>().having((w) => w.hash, 'hash', hashText('new\n')));
      expect(await fs.read(path), 'new\n');
      expect((await fs.list()).where((e) => e.path.contains('.tickify-tmp-')), isEmpty);
    });
    test('writeAtomic: stale when the file changed, and the file is untouched', () async {
      final fs = await make(files);
      final r = await fs.writeAtomic(path, 'new\n', baseHash: hashText('something else'));
      expect(r, isA<Stale>().having((s) => s.currentHash, 'current', hashText(files[path]!)));
      expect(await fs.read(path), files[path]);
    });
    test('writeAtomic: missing when the file is gone; creates without a base hash', () async {
      final fs = await make(files);
      expect(await fs.writeAtomic('A/gone.md', 'x', baseHash: hashText('x')), isA<Missing>());
      expect(await fs.writeAtomic('A/New/folder/n.md', 'n\n'), isA<Written>());
      expect(await fs.read('A/New/folder/n.md'), 'n\n');
    });
    test('createExclusive refuses an existing file', () async {
      final fs = await make(files);
      expect(await fs.createExclusive(path, 'x'), isFalse);
      expect(await fs.read(path), files[path]);
      expect(await fs.createExclusive('A/Triage/A-002 B.md', 'b\n'), isTrue);
      expect(await fs.read('A/Triage/A-002 B.md'), 'b\n');
    });
    test('move into a new folder, and refuse to overwrite', () async {
      final fs = await make(files);
      await fs.move(path, 'B/Moved/README.md');
      expect(await fs.read(path), isNull);
      expect(await fs.read('B/Moved/README.md'), files[path]);
      expect(() => fs.move('README.md', 'B/Moved/README.md'), throwsStateError);
    });
    test('case-only move (R-5)', () async {
      final fs = await make(files);
      const from = 'A/Projects/P-A-001 X/Issues/A-001 Ünïcode títle.md';
      const to = 'A/Projects/P-A-001 X/Issues/A-001 ÜNÏCODE títle.md';
      await fs.move(from, to);
      final listed = (await fs.list()).map((e) => e.path).toList();
      expect(listed, contains(to));
      expect(listed, isNot(contains(from)));
      expect(await fs.read(to), 'héllo · wörld\n');
    });
  });
}

void main() {
  contract('MemoryFs', (f) async => MemoryFs(f));
  contract('LocalFs', (f) async {
    final dir = Directory.systemTemp.createTempSync('tks_io_');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final e in f.entries) {
      File('${dir.path}/${e.key}')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(e.value);
    }
    return LocalFs(dir.path);
  });

  test('a crash between the temp write and the rename leaves the original intact (R-8)', () async {
    final dir = Directory.systemTemp.createTempSync('tks_crash_');
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/T/Issues/T-001 A.md')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('ORIGINAL\n');
    final r = await Process.run(Platform.resolvedExecutable, ['run', 'test/support/crash_writer.dart', dir.path]);
    expect(r.exitCode, 3, reason: '${r.stdout}${r.stderr}');
    expect(File('${dir.path}/T/Issues/T-001 A.md').readAsStringSync(), 'ORIGINAL\n');
    final leftovers = Directory('${dir.path}/T/Issues').listSync().map((e) => e.path.split('/').last).toList();
    expect(leftovers.where((n) => n.startsWith('.tickify-tmp-')), hasLength(1)); // the crashed temp file
    expect((await LocalFs(dir.path).list()).map((e) => e.path), ['T/Issues/T-001 A.md']); // ignored by list()
  });

  test('isExcludedPath follows F-4', () {
    expect(isExcludedPath('README.md'), isFalse);
    expect(isExcludedPath('T/Projects/P/Board.base'), isFalse);
    expect(isExcludedPath('.obsidian/workspace.json'), isTrue);
    expect(isExcludedPath('T/Issues/.tickify-tmp-T-001 X.md'), isTrue);
    expect(isExcludedPath('T/Resources/a.pdf'), isFalse);
    expect(isExcludedPath('.templates/Issue.md'), isFalse);
    expect(isExcludedPath('.templates/Documents/.hidden.md'), isTrue);
    expect(isExcludedPath('Pods/T/.templates/Issue.md'), isTrue);
  });

  group('hashText matches shasum -a 256', () {
    for (final (label, text) in [('ASCII', 'status: Todo\n'), ('UTF-8', 'héllo · wörld — 日本語\n')]) {
      test(label, () async {
        final dir = Directory.systemTemp.createTempSync('tks_hash_');
        addTearDown(() => dir.deleteSync(recursive: true));
        final f = File('${dir.path}/f.md')..writeAsStringSync(text);
        final r = await Process.run('shasum', ['-a', '256', f.path]);
        expect(hashText(text), (r.stdout as String).split(' ').first);
      });
    }
  });
}

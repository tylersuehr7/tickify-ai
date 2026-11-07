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

  test('isExcludedPath follows F-4', () {
    expect(isExcludedPath('README.md'), isFalse);
    expect(isExcludedPath('T/Projects/P/Board.base'), isFalse);
    expect(isExcludedPath('.obsidian/workspace.json'), isTrue);
    expect(isExcludedPath('T/Issues/.tickify-tmp-T-001 X.md'), isTrue);
    expect(isExcludedPath('T/Resources/a.pdf'), isFalse);
    expect(isNoteOrBoard('T/Resources/a.pdf'), isFalse);
    expect(isNoteOrBoard('T/Projects/P/Board.base'), isTrue);
    expect(isNoteOrBoard('T/Issues/T-1 A.md'), isTrue);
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

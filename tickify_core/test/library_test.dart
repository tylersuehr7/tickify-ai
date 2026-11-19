import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
const me = Human('Tyler');

/// The Library (F-33): the workspace's own documents, in folders.
void main() {
  editGoldens('library');

  const readme = '---\ntype: workspace\nformat: 2\ntitle: Test\n---\n\n# Test\n';

  test('everything in a Library is a document, whatever its name; pods are only in Pods/', () {
    expect(kindForPath('Library/README.md'), NoteKind.document);
    expect(kindForPath('Library/Templates/Issue.md'), NoteKind.document);
    expect(kindForPath('Library/Deep/er/Note.md'), NoteKind.document);
    expect(kindForPath('Other/README.md'), NoteKind.other);
    // A pod's Library too (F-33).
    expect(kindForPath('Pods/ORB/Library/Templates/Issue.md'), NoteKind.document);
    expect(kindForPath('Pods/ORB/Library/README.md'), NoteKind.document);
    expect(libraryRootOf('Pods/ORB/Library/Specs/A.md'), 'Pods/ORB/Library');
    expect(libraryRootOf('Library/A.md'), 'Library');
    expect(libraryRootOf('Pods/ORB/Resources/A.md'), isNull);
    expect(libraryRootOf('X/Library/A.md'), isNull);
    // A project's too.
    expect(libraryRootOf('Pods/ORB/Projects/P-ORB-001/Library/Specs/A.md'), 'Pods/ORB/Projects/P-ORB-001/Library');
    expect(kindForPath('Pods/ORB/Projects/P-ORB-001/Library/README.md'), NoteKind.document);
    expect(kindForPath('Pods/ORB/Projects/P-ORB-001/Library/Templates/Issue.md'), NoteKind.document);
    expect(libraryRootOf('Pods/ORB/Projects/P-ORB-001/Resources/A.md'), isNull);
    expect(isLibraryRoot('Pods/ORB/Library'), isTrue);
    expect(isLibraryRoot('Pods/ORB/Library/Specs'), isFalse);
    expect(kindForPath('Pods/ORB/README.md'), NoteKind.podReadme);
    const pod = '---\ntype: pod\nid: RES\nname: Reserved\nformat: 2\nstatuses: [Todo]\nmembers: [Tyler]\n---\n';
    final ws = buildWorkspace({'README.md': readme, 'Reserved/README.md': pod, 'Pods/RES/README.md': pod});
    expect(ws.pods.keys, ['RES']);
    expect(ws.pods['RES']!.folder, 'Pods/RES');
  });

  test('the tree: folders first, then documents, by name; empty folders and folders implied by files', () {
    final ws = buildWorkspace(
      {
        'README.md': readme,
        'Library/zebra.md': '# z\n',
        'Library/Alpha.md': '# a\n',
        'Library/Notes/Plan.md': '# p\n',
        'Library/Notes/pic.png': 'PNG',
        'Library/Deep/Er/Note.md': '# n\n',
        'Orbit/Resources/Not in it.md': '# x\n',
      },
      folders: {'Library', 'Library/Empty', 'Library/Notes'},
    );
    final tree = libraryTree(ws);
    expect(tree.path, 'Library');
    expect(
      [for (final e in tree.children) (e.name, e.folder)],
      [('Deep', true), ('Empty', true), ('Notes', true), ('Alpha', false), ('zebra', false)],
    );
    expect(tree.children.first.children.single.children.single.path, 'Library/Deep/Er/Note.md');
    expect(tree.children[2].children.map((e) => e.name), ['Plan']); // attachments are not listed
    expect(libraryTree(buildWorkspace({'README.md': readme})).children, isEmpty);
    expect(ws.hasFolder('Library/Empty'), isTrue);
    expect(ws.hasFolder('Library/Deep'), isTrue); // implied by a file
    expect(ws.hasFolder('Library/Nope'), isFalse);
  });

  group('on a disk', () {
    late Directory dir;
    late LocalFs fs;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('tks_library_');
      File('${dir.path}/README.md').writeAsStringSync(readme);
      fs = LocalFs(dir.path);
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('folders are listed (empty ones too), made, moved and removed; hidden ones are not listed', () async {
      expect(await fs.makeFolder('Library/Notes/Deep'), isTrue);
      expect(await fs.makeFolder('Library/Notes'), isFalse); // already there
      Directory('${dir.path}/.trash/x').createSync(recursive: true);
      expect(await fs.listFolders(), ['Library', 'Library/Notes', 'Library/Notes/Deep']);
      expect(await fs.removeFolder('Library/Notes'), isFalse); // not empty
      expect(await fs.moveFolder('Library/Notes', 'Library/Planning'), isTrue);
      expect(await fs.moveFolder('Library/Nope', 'Library/X'), isFalse);
      expect(await fs.listFolders(), ['Library', 'Library/Planning', 'Library/Planning/Deep']);
      expect(await fs.moveFolder('Library/Planning', 'Library/planning'), isTrue); // only the case changes
      expect(await fs.listFolders(), contains('Library/planning'));
      expect(await fs.removeFolder('Library/planning/Deep'), isTrue);
      expect(await fs.listFolders(), ['Library', 'Library/planning']);
    });

    test('make a folder, write in it, rename it, delete it; each undoes; the workspace follows', () async {
      var ws = await loadWorkspace(fs);
      Future<Applied> run(Edit e) async {
        final r = await apply(fs, ws, e, me, clock: clock);
        expect(r, isA<Applied>(), reason: r is Rejected ? '${r.problem}' : null);
        ws = (r as Applied).workspace;
        return r;
      }

      final made = await run(const CreateFolder('Library', 'Notes'));
      expect(Directory('${dir.path}/Library/Notes').existsSync(), isTrue);
      expect(ws.hasFolder('Library/Notes'), isTrue);
      expect(libraryTree(ws).children.single.name, 'Notes'); // empty, and still there
      expect((await loadWorkspace(fs)).hasFolder('Library/Notes'), isTrue); // after a reload too
      await run(const CreateDocument('Library/Notes', 'Plan'));
      await run(const CreateDocument('Library', 'Index', body: 'See [[Library/Notes/Plan]].'));
      final renamed = await run(const RenameFolder('Library/Notes', 'Planning'));
      expect(ws.notes.keys, contains('Library/Planning/Plan.md'));
      expect(ws.notes.keys, isNot(contains('Library/Notes/Plan.md')));
      expect(ws.notes['Library/Index.md']!.text, contains('[[Library/Planning/Plan]]'));
      final deleted = await run(const DeleteFolder('Library/Planning'));
      expect(Directory('${dir.path}/Library/Planning').existsSync(), isFalse);
      expect(Directory('${dir.path}/.trash/2026-11-12 100000 Planning').existsSync(), isTrue);
      expect(ws.notes.keys.where((p) => p.contains('Plan.md')), isEmpty); // the trash is not read
      // Undo the delete: back out of the trash, and read again.
      await run(deleted.plan.inverse);
      expect(ws.notes.keys, contains('Library/Planning/Plan.md'));
      expect(ws.hasFolder('Library/Planning'), isTrue);
      // Undo the rename: back where it was, links too.
      await run(renamed.plan.inverse);
      expect(ws.notes.keys, contains('Library/Notes/Plan.md'));
      expect(ws.notes['Library/Index.md']!.text, contains('[[Library/Notes/Plan]]'));
      // Undoing the folder's making is refused while it has something in it; empty, it goes.
      expect(await apply(fs, ws, made.plan.inverse, me, clock: clock), isA<Rejected>());
      await run(const DeleteDocument('Library/Notes/Plan.md'));
      await run(made.plan.inverse);
      expect(Directory('${dir.path}/Library/Notes').existsSync(), isFalse);
      expect(ws.hasFolder('Library/Notes'), isFalse);
    });

    test('a pod has its own Library: folders, documents with a status, moves between libraries', () async {
      const pod = '---\ntype: pod\nid: ORB\nname: Orbit\nformat: 2\nstatuses: [Todo, Done]\nmembers: [Tyler]\n---\n';
      File('${dir.path}/Pods/ORB/README.md')
        ..createSync(recursive: true)
        ..writeAsStringSync(pod);
      var ws = await loadWorkspace(fs);
      Future<Applied> run(Edit e) async {
        final r = await apply(fs, ws, e, me, clock: clock);
        expect(r, isA<Applied>(), reason: r is Rejected ? '${r.problem}' : null);
        ws = (r as Applied).workspace;
        return r;
      }

      await run(const CreateFolder('Pods/ORB/Library', 'Specs'));
      await run(const CreateDocument('Pods/ORB/Library/Specs', 'Engine'));
      expect(
        ws.notes['Pods/ORB/Library/Specs/Engine.md']!.text,
        '---\nstatus: Draft\nversion: "1.0"\ncreated: 2026-11-12T10:00:00-05:00\nupdated: 2026-11-12T10:00:00-05:00\n---\n\n# Engine\n',
      );
      expect(libraryTree(ws, root: 'Pods/ORB/Library').children.single.children.single.name, 'Engine');
      expect(libraryTree(ws).children, isEmpty); // the workspace's Library is another
      await run(const CreateDocument('Library', 'Index', body: 'See [[Pods/ORB/Library/Specs/Engine]].'));
      await run(const MoveToFolder('Pods/ORB/Library/Specs/Engine.md', 'Library'));
      expect(ws.notes['Library/Index.md']!.text, contains('[[Library/Engine]]'));
      await run(const MoveToFolder('Library/Engine.md', 'Pods/ORB/Library'));
      expect(ws.notes.keys, contains('Pods/ORB/Library/Engine.md'));
      // A folder of a pod that isn't, or outside a library: refused.
      for (final e in [const CreateFolder('Nope/Library', 'X'), const CreateDocument('Orbit', 'Loose')]) {
        expect(await apply(fs, ws, e, me, clock: clock), isA<Rejected>(), reason: '$e');
      }
    });

    test('a project has its own Library too: documents with a status, folders', () async {
      const pod = '---\ntype: pod\nid: ORB\nname: Orbit\nformat: 2\nstatuses: [Todo, Done]\nmembers: [Tyler]\n---\n';
      const project = '---\ntype: project\nid: P-ORB-001\ntitle: Engine\nteam: ORB\n---\n\n# P-ORB-001\n';
      void write(String path, String text) => File('${dir.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      write('Pods/ORB/README.md', pod);
      write('Pods/ORB/Projects/P-ORB-001/README.md', project);
      var ws = await loadWorkspace(fs);
      const lib = 'Pods/ORB/Projects/P-ORB-001/Library';
      expect(projectLibrary(ws.project('P-ORB-001')!), lib);
      // New documents and folders go in its Library (a Resources/ folder takes none).
      ws = ((await apply(fs, ws, const CreateFolder(lib, 'Specs'), me, clock: clock)) as Applied).workspace;
      ws = ((await apply(fs, ws, const CreateDocument('$lib/Specs', 'API'), me, clock: clock)) as Applied).workspace;
      expect(ws.notes['$lib/Specs/API.md']!.string('status'), 'Draft'); // the pod's first document status
      expect(
        await apply(fs, ws, const CreateDocument('Pods/ORB/Projects/P-ORB-001/Resources', 'Old'), me, clock: clock),
        isA<Rejected>(),
      );
    });

    test('a deleted document goes to the trash and comes back through undo, even after a reload', () async {
      var ws = await loadWorkspace(fs);
      ws = ((await apply(fs, ws, const CreateDocument('Library', 'Plan'), me, clock: clock)) as Applied).workspace;
      final gone = (await apply(fs, ws, const DeleteDocument('Library/Plan.md'), me, clock: clock)) as Applied;
      expect(gone.workspace.notes.containsKey('Library/Plan.md'), isFalse);
      expect(File('${dir.path}/.trash/2026-11-12 100000 Plan.md').existsSync(), isTrue);
      final fresh = await loadWorkspace(fs);
      final undo = planUndo(fresh, gone.plan.inverse, const {}, clock);
      expect(undo, isA<Planned>(), reason: undo is Rejected ? '${undo.problem}' : null);
      final back = await apply(fs, fresh, RestoreFiles((undo as Planned).plan.changes), me, clock: clock);
      expect((back as Applied).workspace.notes.containsKey('Library/Plan.md'), isTrue);
    });
  });

  test('in memory, folders behave as on a disk', () async {
    final fs = MemoryFs({'README.md': readme});
    expect(await fs.makeFolder('Library/A'), isTrue);
    expect(await fs.listFolders(), ['Library', 'Library/A']);
    expect(await fs.makeFolder('Library/A'), isFalse);
    await fs.writeAtomic('Library/A/x.md', '# x\n');
    expect(await fs.removeFolder('Library/A'), isFalse);
    expect(await fs.moveFolder('Library/A', 'Library/B'), isTrue);
    expect(await fs.read('Library/B/x.md'), '# x\n');
    expect(await fs.listFolders(), ['Library', 'Library/B']);
  });
}

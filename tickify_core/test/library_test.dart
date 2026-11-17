import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));
const me = Human('Tyler');

/// The Library (F-37): the workspace's own documents, in folders.
void main() {
  editGoldens('library');

  const readme = '---\ntype: workspace\nformat: 1\ntitle: Test\n---\n\n# Test\n';

  test('everything in the Library is a document, whatever its name; a reserved folder is never a team', () {
    expect(kindForPath('_Library/README.md'), NoteKind.document);
    expect(kindForPath('_Library/Templates/Issue.md'), NoteKind.document);
    expect(kindForPath('_Library/Deep/er/Note.md'), NoteKind.document);
    expect(kindForPath('_Other/README.md'), NoteKind.document);
    // A team's Library too (F-37).
    expect(kindForPath('Orbit/_Library/Templates/Issue.md'), NoteKind.document);
    expect(kindForPath('Orbit/_Library/README.md'), NoteKind.document);
    expect(libraryRootOf('Orbit/_Library/Specs/A.md'), 'Orbit/_Library');
    expect(libraryRootOf('_Library/A.md'), '_Library');
    expect(libraryRootOf('Orbit/Resources/A.md'), isNull);
    expect(libraryRootOf('_X/_Library/A.md'), isNull);
    // A project's too.
    expect(
      libraryRootOf('Orbit/Projects/P-ORB-001 Engine/_Library/Specs/A.md'),
      'Orbit/Projects/P-ORB-001 Engine/_Library',
    );
    expect(kindForPath('Orbit/Projects/P-ORB-001 Engine/_Library/README.md'), NoteKind.document);
    expect(kindForPath('Orbit/Projects/P-ORB-001 Engine/_Library/Templates/Issue.md'), NoteKind.document);
    expect(libraryRootOf('Orbit/Projects/P-ORB-001 Engine/Resources/A.md'), isNull);
    expect(isLibraryRoot('Orbit/_Library'), isTrue);
    expect(isLibraryRoot('Orbit/_Library/Specs'), isFalse);
    expect(kindForPath('Orbit/README.md'), NoteKind.teamReadme);
    const team = '---\ntype: team\nkey: RES\nname: _Reserved\nformat: 1\nstatuses: [Todo]\nmembers: [Tyler]\n---\n';
    final ws = buildWorkspace({'README.md': readme, '_Reserved/README.md': team});
    expect(ws.teams, isEmpty);
    expect(ws.problems.map((p) => p.code), contains('team-folder-reserved'));
  });

  test('the tree: folders first, then documents, by name; empty folders and folders implied by files', () {
    final ws = buildWorkspace(
      {
        'README.md': readme,
        '_Library/zebra.md': '# z\n',
        '_Library/Alpha.md': '# a\n',
        '_Library/Notes/Plan.md': '# p\n',
        '_Library/Notes/pic.png': 'PNG',
        '_Library/Deep/Er/Note.md': '# n\n',
        'Orbit/Resources/Not in it.md': '# x\n',
      },
      folders: {'_Library', '_Library/Empty', '_Library/Notes'},
    );
    final tree = libraryTree(ws);
    expect(tree.path, '_Library');
    expect(
      [for (final e in tree.children) (e.name, e.folder)],
      [('Deep', true), ('Empty', true), ('Notes', true), ('Alpha', false), ('zebra', false)],
    );
    expect(tree.children.first.children.single.children.single.path, '_Library/Deep/Er/Note.md');
    expect(tree.children[2].children.map((e) => e.name), ['Plan']); // attachments are not listed
    expect(libraryTree(buildWorkspace({'README.md': readme})).children, isEmpty);
    expect(ws.hasFolder('_Library/Empty'), isTrue);
    expect(ws.hasFolder('_Library/Deep'), isTrue); // implied by a file
    expect(ws.hasFolder('_Library/Nope'), isFalse);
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
      expect(await fs.makeFolder('_Library/Notes/Deep'), isTrue);
      expect(await fs.makeFolder('_Library/Notes'), isFalse); // already there
      Directory('${dir.path}/.trash/x').createSync(recursive: true);
      expect(await fs.listFolders(), ['_Library', '_Library/Notes', '_Library/Notes/Deep']);
      expect(await fs.removeFolder('_Library/Notes'), isFalse); // not empty
      expect(await fs.moveFolder('_Library/Notes', '_Library/Planning'), isTrue);
      expect(await fs.moveFolder('_Library/Nope', '_Library/X'), isFalse);
      expect(await fs.listFolders(), ['_Library', '_Library/Planning', '_Library/Planning/Deep']);
      expect(await fs.moveFolder('_Library/Planning', '_Library/planning'), isTrue); // only the case changes
      expect(await fs.listFolders(), contains('_Library/planning'));
      expect(await fs.removeFolder('_Library/planning/Deep'), isTrue);
      expect(await fs.listFolders(), ['_Library', '_Library/planning']);
    });

    test('make a folder, write in it, rename it, delete it; each undoes; the workspace follows', () async {
      var ws = await loadWorkspace(fs);
      Future<Applied> run(Edit e) async {
        final r = await apply(fs, ws, e, me, clock: clock);
        expect(r, isA<Applied>(), reason: r is Rejected ? '${r.problem}' : null);
        ws = (r as Applied).workspace;
        return r;
      }

      final made = await run(const CreateFolder('_Library', 'Notes'));
      expect(Directory('${dir.path}/_Library/Notes').existsSync(), isTrue);
      expect(ws.hasFolder('_Library/Notes'), isTrue);
      expect(libraryTree(ws).children.single.name, 'Notes'); // empty, and still there
      expect((await loadWorkspace(fs)).hasFolder('_Library/Notes'), isTrue); // after a reload too
      await run(const CreateDocument('_Library/Notes', 'Plan'));
      await run(const CreateDocument('_Library', 'Index', body: 'See [[_Library/Notes/Plan]].'));
      final renamed = await run(const RenameFolder('_Library/Notes', 'Planning'));
      expect(ws.notes.keys, contains('_Library/Planning/Plan.md'));
      expect(ws.notes.keys, isNot(contains('_Library/Notes/Plan.md')));
      expect(ws.notes['_Library/Index.md']!.text, contains('[[_Library/Planning/Plan]]'));
      final deleted = await run(const DeleteFolder('_Library/Planning'));
      expect(Directory('${dir.path}/_Library/Planning').existsSync(), isFalse);
      expect(Directory('${dir.path}/.trash/2026-11-12 100000 Planning').existsSync(), isTrue);
      expect(ws.notes.keys.where((p) => p.contains('Plan.md')), isEmpty); // the trash is not read
      // Undo the delete: back out of the trash, and read again.
      await run(deleted.plan.inverse);
      expect(ws.notes.keys, contains('_Library/Planning/Plan.md'));
      expect(ws.hasFolder('_Library/Planning'), isTrue);
      // Undo the rename: back where it was, links too.
      await run(renamed.plan.inverse);
      expect(ws.notes.keys, contains('_Library/Notes/Plan.md'));
      expect(ws.notes['_Library/Index.md']!.text, contains('[[_Library/Notes/Plan]]'));
      // Undoing the folder's making is refused while it has something in it; empty, it goes.
      expect(await apply(fs, ws, made.plan.inverse, me, clock: clock), isA<Rejected>());
      await run(const DeleteDocument('_Library/Notes/Plan.md'));
      await run(made.plan.inverse);
      expect(Directory('${dir.path}/_Library/Notes').existsSync(), isFalse);
      expect(ws.hasFolder('_Library/Notes'), isFalse);
    });

    test('a team has its own Library: folders, documents with a status, moves between libraries', () async {
      const team = '---\ntype: team\nkey: ORB\nname: Orbit\nformat: 1\nstatuses: [Todo, Done]\nmembers: [Tyler]\n---\n';
      File('${dir.path}/Orbit/README.md')
        ..createSync(recursive: true)
        ..writeAsStringSync(team);
      var ws = await loadWorkspace(fs);
      Future<Applied> run(Edit e) async {
        final r = await apply(fs, ws, e, me, clock: clock);
        expect(r, isA<Applied>(), reason: r is Rejected ? '${r.problem}' : null);
        ws = (r as Applied).workspace;
        return r;
      }

      await run(const CreateFolder('Orbit/_Library', 'Specs'));
      await run(const CreateDocument('Orbit/_Library/Specs', 'Engine'));
      expect(
        ws.notes['Orbit/_Library/Specs/Engine.md']!.text,
        '---\nstatus: Draft\nversion: "1.0"\ncreated: 2026-11-12\nupdated: 2026-11-12\n---\n\n# Engine\n',
      );
      expect(libraryTree(ws, root: 'Orbit/_Library').children.single.children.single.name, 'Engine');
      expect(libraryTree(ws).children, isEmpty); // the workspace's Library is another
      await run(const CreateDocument('_Library', 'Index', body: 'See [[Orbit/_Library/Specs/Engine]].'));
      await run(const MoveToFolder('Orbit/_Library/Specs/Engine.md', '_Library'));
      expect(ws.notes['_Library/Index.md']!.text, contains('[[_Library/Engine]]'));
      await run(const MoveToFolder('_Library/Engine.md', 'Orbit/_Library'));
      expect(ws.notes.keys, contains('Orbit/_Library/Engine.md'));
      // A folder of a team that isn't, or outside a library: refused.
      for (final e in [const CreateFolder('Nope/_Library', 'X'), const CreateDocument('Orbit', 'Loose')]) {
        expect(await apply(fs, ws, e, me, clock: clock), isA<Rejected>(), reason: '$e');
      }
    });

    test('a team\'s Resources/ moves into its Library: whole when there is none, by name into one, undone', () async {
      const team = '---\ntype: team\nkey: ORB\nname: Orbit\nformat: 1\nstatuses: [Todo, Done]\nmembers: [Tyler]\n---\n';
      void write(String path, String text) => File('${dir.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      write('Orbit/README.md', team);
      write('Orbit/Resources/Vision.md', '# Vision\n');
      write('Orbit/Resources/Specs/Engine.md', '# Engine\n');
      write('Orbit/Resources/Specs/pic.png', 'PNG');
      write(
        '_Library/Index.md',
        '# Index\n\n[[Orbit/Resources/Specs/Engine]] and [[Vision]], ![[Orbit/Resources/Specs/pic.png]]\n',
      );
      var ws = await loadWorkspace(fs);
      final whole = (await apply(fs, ws, const MoveResourcesToLibrary('ORB'), me, clock: clock)) as Applied;
      ws = whole.workspace;
      expect(ws.notes.keys, containsAll(['Orbit/_Library/Vision.md', 'Orbit/_Library/Specs/Engine.md']));
      expect(File('${dir.path}/Orbit/_Library/Specs/pic.png').existsSync(), isTrue);
      expect(Directory('${dir.path}/Orbit/Resources').existsSync(), isFalse);
      expect(
        ws.notes['_Library/Index.md']!.text,
        contains('[[Orbit/_Library/Specs/Engine]] and [[Vision]], ![[Orbit/_Library/Specs/pic.png]]'),
      );
      expect(lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'team-resources'), isEmpty);
      ws = ((await apply(fs, ws, whole.plan.inverse, me, clock: clock)) as Applied).workspace;
      expect(ws.notes.keys, contains('Orbit/Resources/Specs/Engine.md'));
      expect(ws.notes['_Library/Index.md']!.text, contains('[[Orbit/Resources/Specs/Engine]]'));
      // Into a Library that is there: by name, and nothing moves when a name is taken.
      write('Orbit/_Library/Specs/Other.md', '# Other\n');
      ws = await loadWorkspace(fs);
      final taken = await apply(fs, ws, const MoveResourcesToLibrary('ORB'), me, clock: clock);
      expect((taken as Rejected).problem.code, 'exists');
      File('${dir.path}/Orbit/_Library/Specs/Other.md').deleteSync();
      Directory('${dir.path}/Orbit/_Library/Specs').deleteSync();
      write('Orbit/_Library/Kept.md', '# Kept\n');
      ws = await loadWorkspace(fs);
      final merged = (await apply(fs, ws, const MoveResourcesToLibrary('ORB'), me, clock: clock)) as Applied;
      ws = merged.workspace;
      expect(ws.notes.keys.where((p) => p.startsWith('Orbit/')).toSet(), {
        'Orbit/README.md',
        'Orbit/_Library/Kept.md',
        'Orbit/_Library/Vision.md',
        'Orbit/_Library/Specs/Engine.md',
      });
      ws = ((await apply(fs, ws, merged.plan.inverse, me, clock: clock)) as Applied).workspace;
      expect(ws.notes.keys, containsAll(['Orbit/Resources/Vision.md', 'Orbit/_Library/Kept.md']));
    });

    test('a project has its own Library too: documents with a status, folders; its old Resources/ moves in', () async {
      const team = '---\ntype: team\nkey: ORB\nname: Orbit\nformat: 1\nstatuses: [Todo, Done]\nmembers: [Tyler]\n---\n';
      const project = '---\ntype: project\nid: P-ORB-001\ntitle: Engine\nteam: ORB\n---\n\n# P-ORB-001 Engine\n';
      void write(String path, String text) => File('${dir.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      write('Orbit/README.md', team);
      write('Orbit/Projects/P-ORB-001 Engine/README.md', project);
      write('Orbit/Projects/P-ORB-001 Engine/Resources/Design.md', '# Design\n');
      var ws = await loadWorkspace(fs);
      const lib = 'Orbit/Projects/P-ORB-001 Engine/_Library';
      expect(projectLibrary(ws.project('P-ORB-001')!), lib);
      final warned = lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'project-resources').single;
      expect(warned.path, 'Orbit/Projects/P-ORB-001 Engine/Resources');
      expect(warned.fix, isA<MoveResourcesToLibrary>().having((e) => e.owner, 'owner', 'P-ORB-001'));
      ws = ((await apply(fs, ws, warned.fix!, me, clock: clock)) as Applied).workspace;
      expect(ws.notes.keys, contains('$lib/Design.md'));
      expect(lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'project-resources'), isEmpty);
      // New documents and folders go in its Library (its old Resources/ takes none).
      ws = ((await apply(fs, ws, const CreateFolder(lib, 'Specs'), me, clock: clock)) as Applied).workspace;
      ws = ((await apply(fs, ws, const CreateDocument('$lib/Specs', 'API'), me, clock: clock)) as Applied).workspace;
      expect(ws.notes['$lib/Specs/API.md']!.string('status'), 'Draft'); // the team's first document status
      expect(
        await apply(fs, ws, const CreateDocument('Orbit/Projects/P-ORB-001 Engine/Resources', 'Old'), me, clock: clock),
        isA<Rejected>(),
      );
    });

    test('a deleted document goes to the trash and comes back through undo, even after a reload', () async {
      var ws = await loadWorkspace(fs);
      ws = ((await apply(fs, ws, const CreateDocument('_Library', 'Plan'), me, clock: clock)) as Applied).workspace;
      final gone = (await apply(fs, ws, const DeleteDocument('_Library/Plan.md'), me, clock: clock)) as Applied;
      expect(gone.workspace.notes.containsKey('_Library/Plan.md'), isFalse);
      expect(File('${dir.path}/.trash/2026-11-12 100000 Plan.md').existsSync(), isTrue);
      final fresh = await loadWorkspace(fs);
      final undo = planUndo(fresh, gone.plan.inverse, const {}, clock);
      expect(undo, isA<Planned>(), reason: undo is Rejected ? '${undo.problem}' : null);
      final back = await apply(fs, fresh, RestoreFiles((undo as Planned).plan.changes), me, clock: clock);
      expect((back as Applied).workspace.notes.containsKey('_Library/Plan.md'), isTrue);
    });
  });

  test('in memory, folders behave as on a disk', () async {
    final fs = MemoryFs({'README.md': readme});
    expect(await fs.makeFolder('_Library/A'), isTrue);
    expect(await fs.listFolders(), ['_Library', '_Library/A']);
    expect(await fs.makeFolder('_Library/A'), isFalse);
    await fs.writeAtomic('_Library/A/x.md', '# x\n');
    expect(await fs.removeFolder('_Library/A'), isFalse);
    expect(await fs.moveFolder('_Library/A', '_Library/B'), isTrue);
    expect(await fs.read('_Library/B/x.md'), '# x\n');
    expect(await fs.listFolders(), ['_Library', '_Library/B']);
  });
}

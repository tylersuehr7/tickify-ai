import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/library/library_rules.dart';
import 'package:tickify_core/tickify_core.dart';

/// Which rows the Library shows.
void main() {
  final ws = buildWorkspace(
    {
      'README.md': '---\ntype: workspace\nformat: 2\ntitle: T\n---\n',
      'Library/Index.md': '# Index\n',
      'Library/Notes/Plan.md': '# Plan\n',
      'Library/Notes/Deep/Old.md': '# Old\n',
    },
    folders: {'Library/Empty'},
  );
  final tree = libraryTree(ws);
  List<String> show(Set<String> open, {LibraryDraft? draft}) => [
    for (final r in libraryRows(tree, open, draft: draft))
      switch (r) {
        EntryRow(:final entry, :final open) =>
          '${'  ' * r.depth}${entry.name}${entry.folder ? (open ? ' v' : ' >') : ''}',
        DraftRow(:final draft) => '${'  ' * r.depth}[new ${draft.folder ? 'folder' : 'document'}]',
        SectionRow() || EmptyRow() => '?', // only in the combined Library
      },
  ];

  test('closed folders hide what is in them; open ones show it, a level in', () {
    expect(show({}), ['Empty >', 'Notes >', 'Index']);
    expect(show({'Library/Notes'}), ['Empty >', 'Notes v', '  Deep >', '  Plan', 'Index']);
    expect(show({'Library/Notes', 'Library/Notes/Deep'}), [
      'Empty >',
      'Notes v',
      '  Deep v',
      '    Old',
      '  Plan',
      'Index',
    ]);
  });

  test('a new document or folder is named first in its folder, which opens for it', () {
    expect(show({}, draft: const LibraryDraft('Library', folder: true)), [
      '[new folder]',
      'Empty >',
      'Notes >',
      'Index',
    ]);
    expect(show({}, draft: const LibraryDraft('Library/Notes', folder: false)), [
      'Empty >',
      'Notes v',
      '  [new document]',
      '  Deep >',
      '  Plan',
      'Index',
    ]);
  });

  test('counts and renames', () {
    expect(documentCount(tree), 3);
    expect(documentCount(tree.children[1]), 2); // Notes, Deep included
    expect(renamedOpen({'Library/Notes', 'Library/Notes/Deep', 'Library/Empty'}, 'Library/Notes', 'Library/Plans'), {
      'Library/Plans',
      'Library/Plans/Deep',
      'Library/Empty',
    });
  });

  test('where a drop is allowed: anywhere new, never into itself or below itself', () {
    expect(canMoveInto('Library/Notes/Plan.md', 'Library'), isTrue);
    expect(canMoveInto('Library/Notes/Plan.md', 'Library/Notes'), isFalse); // already there
    expect(canMoveInto('Library/Notes', 'Library/Archive'), isTrue);
    expect(canMoveInto('Library/Notes', 'Library/Notes'), isFalse);
    expect(canMoveInto('Library/Notes', 'Library/Notes/Deep'), isFalse);
    expect(canMoveInto('Library/Notes', 'Library/Notes2'), isTrue); // a name that only starts the same
    expect(canMoveInto('Library/Index.md', 'Library'), isFalse);
  });

  group('the combined Library', () {
    String pod(String id, String name) => '---\ntype: pod\nid: $id\nname: $name\nformat: 2\n---\n';
    String project(String id, String pod, String title) =>
        '---\ntype: project\nid: $id\ntitle: "$title"\npod: $pod\nstatus: Active\n---\n';
    final all = buildWorkspace(
      {
        'README.md': '---\ntype: workspace\nformat: 2\ntitle: T\n---\n',
        'Library/Index.md': '# Index\n',
        'Library/Notes/Plan.md': '# Plan\n',
        'Pods/ORB/README.md': pod('ORB', 'Orbit'),
        'Pods/ORB/Library/Vision.md': '# Vision\n',
        'Pods/ORB/Projects/P-ORB-002/README.md': project('P-ORB-002', 'ORB', 'Docs'),
        'Pods/ORB/Projects/P-ORB-002/Library/Guide.md': '# Guide\n',
        'Pods/ORB/Projects/P-ORB-001/README.md': project('P-ORB-001', 'ORB', 'Engine'),
        'Pods/ORB/Projects/P-ORB-001/Library/Specs/Design.md': '# Design\n',
        'Pods/ORB/Projects/P-ORB-003/README.md': project('P-ORB-003', 'ORB', 'Empty'),
        'Pods/HAR/README.md': pod('HAR', 'Harbor'),
        'Pods/HAR/Projects/P-HAR-001/README.md': project('P-HAR-001', 'HAR', 'Dock'),
        'Pods/HAR/Projects/P-HAR-001/Library/Berths.md': '# Berths\n',
        'Pods/ZED/README.md': pod('ZED', 'atlas'),
        'Pods/EMP/README.md': pod('EMP', 'Empty'), // nothing in its library, no project with any: no section
        'Pods/EMP/Projects/P-EMP-001/README.md': project('P-EMP-001', 'EMP', 'Bare'),
      },
      folders: {'Pods/ZED/Library/Maps'},
    );
    // Nothing of the workspace's own; one pod with a document.
    final bare = librarySections(
      buildWorkspace({
        'README.md': '---\ntype: workspace\nformat: 2\ntitle: T\n---\n',
        'Pods/ORB/README.md': pod('ORB', 'Orbit'),
        'Pods/ORB/Library/Vision.md': '# Vision\n',
        'Pods/HAR/README.md': pod('HAR', 'Harbor'),
      }),
    );
    final sections = librarySections(all);
    List<String> show({
      Set<String> open = const {},
      Set<String> collapsed = const {},
      LibraryDraft? draft,
      List<LibrarySection>? of,
    }) => [
      for (final r in combinedLibraryRows(of ?? sections, open, collapsed, draft: draft))
        '${'  ' * r.depth}${switch (r) {
          SectionRow(:final section, :final open, :final documents) => '[${section.project ?? section.title}] $documents${open ? '' : ' >'}',
          EntryRow(:final entry, :final open) => '${entry.name}${entry.folder ? (open ? ' v' : ' >') : ''}',
          EmptyRow() => '(nothing)',
          DraftRow(:final draft) => '[new ${draft.folder ? 'folder' : 'document'}]',
        }}',
    ];

    test('sections: the workspace, then pods by name, each with its projects by ID; nothing for an empty library', () {
      expect(
        [for (final s in sections) s.root],
        [
          'Library',
          'Pods/ZED/Library', // atlas: case aside
          'Pods/HAR/Library', // nothing of its own, but a project's: its heading shows, over the project's
          'Pods/HAR/Projects/P-HAR-001/Library',
          'Pods/ORB/Library',
          'Pods/ORB/Projects/P-ORB-001/Library',
          'Pods/ORB/Projects/P-ORB-002/Library',
        ],
      );
      expect(sections.any((s) => s.pod == 'EMP'), isFalse); // an empty pod has no section
      expect(sections[1].isEmpty, isFalse); // a folder alone is something
      expect([for (final s in bare) s.root], ['Library', 'Pods/ORB/Library']); // the workspace's always shows
      expect(sections.first.owner, LibraryOwner.workspace);
      expect(sections.first.title, 'Workspace');
      final design = sections[5];
      expect(
        (design.owner, design.title, design.pod, design.project, design.projectStatus),
        (LibraryOwner.project, 'Engine', 'ORB', 'P-ORB-001', 'Active'),
      );
      expect(libraryTotals(sections), (documents: 6, folders: 3));
    });

    test('rows: headings, what is in each a level in, projects under their pod; an empty Workspace says so', () {
      expect(show(), [
        '[Workspace] 2',
        '  Notes >',
        '  Index',
        '[atlas] 0',
        '  Maps >',
        '[Harbor] 1', // nothing of its own, and no line saying so: its project's document counts, as a folder's folders do
        '  [P-HAR-001] 1',
        '    Berths',
        '[Orbit] 3',
        '  Vision',
        '  [P-ORB-001] 1',
        '    Specs >',
        '  [P-ORB-002] 1',
        '    Guide',
      ]);
      expect(show(of: bare), ['[Workspace] 0', '  (nothing)', '[Orbit] 1', '  Vision']);
    });

    test('a folded section hides its rows; a folded pod its projects too; folding a project leaves the pod', () {
      expect(show(collapsed: {'Library', 'Pods/ORB/Library', 'Pods/HAR/Projects/P-HAR-001/Library'}), [
        '[Workspace] 2 >',
        '[atlas] 0',
        '  Maps >',
        '[Harbor] 1',
        '  [P-HAR-001] 1 >',
        '[Orbit] 3 >',
      ]);
    });

    test('a draft opens the section it goes to (and the pod above a project) and shows first in it', () {
      const folded = {'Pods/ORB/Library', 'Pods/ORB/Projects/P-ORB-001/Library', 'Pods/ZED/Library'};
      expect(
        show(
          collapsed: folded,
          draft: const LibraryDraft('Pods/ORB/Projects/P-ORB-001/Library', folder: false),
        ).skip(7),
        [
          '[Orbit] 3',
          '  Vision',
          '  [P-ORB-001] 1',
          '    [new document]',
          '    Specs >',
          '  [P-ORB-002] 1',
          '    Guide',
        ],
      );
      expect(show(collapsed: folded, draft: const LibraryDraft('Pods/ZED/Library', folder: true)).sublist(3, 5), [
        '[atlas] 0',
        '  [new folder]',
      ]);
      expect(show(of: bare, collapsed: {'Library'}, draft: const LibraryDraft('Library', folder: false)).take(2), [
        '[Workspace] 0',
        '  [new document]', // instead of the empty line
      ]);
    });

    test('new things go to the cursor\'s library, the workspace\'s when it is nowhere', () {
      expect(newTargetRoot(sections, null), 'Library');
      expect(newTargetRoot(sections, 'Library/Notes/Plan.md'), 'Library');
      expect(newTargetRoot(sections, 'Pods/ORB/Library'), 'Pods/ORB/Library'); // on a heading
      expect(
        newTargetRoot(sections, 'Pods/ORB/Projects/P-ORB-001/Library/Specs'),
        'Pods/ORB/Projects/P-ORB-001/Library',
      );
      expect(newTargetRoot(sections, 'Pods/ORB/Projects/P-ORB-003/Library'), 'Library'); // not a section shown
    });

    test('a drop goes into a folder, beside a document, to the top of a heading\'s or an empty line\'s library', () {
      final rows = combinedLibraryRows(sections, const {}, const {});
      String at(int k) => dropFolderOf(rows[k]);
      expect(at(0), 'Library');
      expect(at(1), 'Library/Notes');
      expect(at(2), 'Library');
      expect(at(4), 'Pods/ZED/Library/Maps');
      expect(at(5), 'Pods/HAR/Library'); // a heading with nothing of its own under it
      expect(dropFolderOf(combinedLibraryRows(bare, const {}, const {})[1]), 'Library'); // (nothing)
      expect(at(6), 'Pods/HAR/Projects/P-HAR-001/Library');
      expect(at(9), 'Pods/ORB/Library'); // beside Vision
    });

    test('the cursor walks every heading and row, skipping empty lines, and stops at the ends', () {
      final rows = combinedLibraryRows(sections, const {}, const {});
      expect(cursorAfter(rows, null, 1), 'Library');
      expect(cursorAfter(rows, null, -1), 'Pods/ORB/Projects/P-ORB-002/Library/Guide.md');
      expect(cursorAfter(rows, 'Library', -1), 'Library');
      expect(cursorAfter(rows, 'Library/Index.md', 1), 'Pods/ZED/Library');
      expect(cursorAfter(rows, 'Pods/ZED/Library/Maps', 1), 'Pods/HAR/Library');
      expect(cursorAfter(rows, 'Pods/HAR/Library', -1), 'Pods/ZED/Library/Maps');
      final few = combinedLibraryRows(bare, const {}, const {});
      expect(cursorAfter(few, 'Library', 1), 'Pods/ORB/Library'); // past (nothing)
      expect(cursorAfter(few, 'Pods/ORB/Library', -1), 'Library');
      expect(cursorAfter(rows, 'gone', 1), 'Library');
      expect(cursorAfter(const [], null, 1), isNull);
    });

    test('a row\'s parent: its folder, its section\'s heading, a project\'s pod', () {
      final rows = combinedLibraryRows(sections, {'Library/Notes'}, const {});
      expect(parentRowOf(rows, 'Library/Notes/Plan.md'), 'Library/Notes');
      expect(parentRowOf(rows, 'Library/Notes'), 'Library');
      expect(parentRowOf(rows, 'Library'), isNull);
      expect(parentRowOf(rows, 'Pods/ORB/Projects/P-ORB-001/Library'), 'Pods/ORB/Library');
      expect(parentRowOf(rows, 'Pods/ORB/Projects/P-ORB-001/Library/Specs'), 'Pods/ORB/Projects/P-ORB-001/Library');
    });
  });
}

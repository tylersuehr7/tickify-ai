import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/library/library_rules.dart';
import 'package:tickify_app/library/library_view_model.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support.dart';

/// The Library's model, against real files.
void main() {
  final opened = Opened();
  tearDown(() => opened.dispose());

  /// The workspace's own rows (its section's folders and documents).
  List<EntryRow> own(LibraryViewModel vm) => [
    for (final r in vm.rows)
      if (r is EntryRow && r.entry.path.startsWith('Library/')) r,
  ];

  test('make a folder and a document in it (which opens); rename the folder (it stays open); trash; undo', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    repository.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00Z'));
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    expect(own(vm), isEmpty);
    expect(vm.rows[1], isA<EmptyRow>()); // under the Workspace heading: nothing here yet

    vm.startNew(libraryFolder, folder: true);
    expect(vm.rows[1], isA<DraftRow>()); // in its place
    expect(await vm.commit('Notes'), isTrue);
    expect(Directory('$ws/Library/Notes').existsSync(), isTrue);
    expect(vm.draft, isNull);
    expect(own(vm).single.entry.path, 'Library/Notes'); // empty, still listed

    vm.startNew('Library/Notes', folder: false);
    expect(await vm.commit('Plan'), isTrue);
    expect(File('$ws/Library/Notes/Plan.md').readAsStringSync(), contains('# Plan'));
    expect(nav.current, const DocTarget('Library/Notes/Plan.md')); // opened to write in
    expect(own(vm).map((r) => r.entry.name), ['Notes', 'Plan']); // Notes is open

    vm.startRename('Library/Notes');
    expect(await vm.commit('Planning'), isTrue);
    expect(Directory('$ws/Library/Planning').existsSync(), isTrue);
    expect(own(vm).map((r) => r.entry.path), ['Library/Planning', 'Library/Planning/Plan.md']);

    final trashed = Directory('$ws/.trash').listSync().map((e) => e.path).toSet(); // the fixture's own
    await vm.delete('Library/Planning/Plan.md');
    expect(File('$ws/Library/Planning/Plan.md').existsSync(), isFalse);
    expect(
      Directory('$ws/.trash').listSync().map((e) => e.path).where((p) => !trashed.contains(p)).single,
      endsWith('Plan.md'),
    );
    expect(repository.notice.value?.text, 'Moved Plan to the trash');
    await repository.undo();
    expect(File('$ws/Library/Planning/Plan.md').existsSync(), isTrue);
    expect(own(vm).length, 2);
  });

  test('a name already taken is refused and the field stays, saying why; a blank name or Esc leaves it', () async {
    final (:repository, :nav, ws: _) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    vm.startNew(libraryFolder, folder: true);
    await vm.commit('Notes');
    vm.startNew(libraryFolder, folder: true);
    expect(await vm.commit('notes'), isFalse);
    expect(vm.draft, isNotNull);
    expect(vm.error, contains('already'));
    expect(await vm.commit('  '), isTrue); // blank: leave it
    expect(vm.draft, isNull);
    vm.startRename('Library/Notes');
    vm.cancel();
    expect(vm.renaming, isNull);
  });

  const orb = 'Pods/ORB/Library', har = 'Pods/HAR/Library', engine = 'Pods/ORB/Projects/P-ORB-001/Library';

  /// The rows, a line each: headings in brackets, a level per two spaces.
  List<String> show(LibraryViewModel vm) => [
    for (final r in vm.rows)
      '${'  ' * r.depth}${switch (r) {
        SectionRow(:final section, :final open) => '[${section.project ?? section.title}]${open ? '' : ' >'}',
        EntryRow(:final entry) => entry.name,
        EmptyRow() => '(nothing)',
        DraftRow() => '[new]',
      }}',
  ];

  test('the combined Library: every library with something in it a section; one pod\'s or one project\'s is its rows alone', () async {
    final (:repository, :nav, ws: _) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    expect(vm.combined, isTrue);
    expect(show(vm), [
      '[Workspace]', // always, to make or drop things there
      '  (nothing)',
      '[Orbit]', // Harbor has nothing in its library: no section
      '  Vision',
      '  [P-ORB-001]',
      '    Design',
    ]);
    expect(vm.isEmpty, isFalse);

    final pod = LibraryViewModel(repository: repository, nav: nav, pod: 'ORB');
    addTearDown(pod.dispose);
    expect((pod.combined, pod.root), (false, orb));
    expect(show(pod), ['Vision']);
    final project = LibraryViewModel(repository: repository, nav: nav, project: 'P-ORB-001');
    addTearDown(project.dispose);
    expect(project.root, engine);
    expect(show(project), ['Design']);
    expect(LibraryViewModel(repository: repository, nav: nav, pod: 'HAR').isEmpty, isTrue);
  });

  test('new things go to the section the cursor is in, the workspace\'s at first; a folded one opens for it', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    expect(vm.newTarget, libraryFolder);
    expect(vm.newTargetSection?.title, 'Workspace');

    await repository.apply(const CreateDocument(har, 'Charts')); // Harbor has a section once it has something
    vm.toggle(har); // fold Harbor: the cursor is on its heading
    expect(vm.newTarget, har);
    vm.startNew(vm.newTarget, folder: false);
    expect(show(vm).sublist(2, 4), ['[Harbor]', '  [new]']); // open again, the field in it
    expect(await vm.commit('Tides'), isTrue);
    expect(File('$ws/Pods/HAR/Library/Tides.md').existsSync(), isTrue);
    expect(nav.current, const DocTarget('Pods/HAR/Library/Tides.md'));

    // On a document in a project's library: beside nothing in particular, at the top of that library.
    vm.cursor = '$engine/Design.md';
    vm.startNew(vm.newTarget, folder: true);
    expect(await vm.commit('Specs'), isTrue);
    expect(Directory('$ws/$engine/Specs').existsSync(), isTrue);
  });

  test('a move across sections moves the file to that library; undo brings it back; a folded target opens', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    vm.toggle(libraryFolder); // folded
    await vm.move('$orb/Vision.md', libraryFolder);
    expect(File('$ws/Library/Vision.md').existsSync(), isTrue);
    expect(File('$ws/$orb/Vision.md').existsSync(), isFalse);
    // Orbit's own library is empty now, but a project of its has a document: its heading stays, over the project's.
    expect(show(vm), ['[Workspace]', '  Vision', '[Orbit]', '  [P-ORB-001]', '    Design']);
    expect(vm.cursor, 'Library/Vision.md');
    await repository.undo();
    expect(File('$ws/$orb/Vision.md').existsSync(), isTrue);
    expect(show(vm).take(2), ['[Workspace]', '  (nothing)']);

    // A folder, with what is in it, into a project's library.
    await repository.apply(const CreateFolder(libraryFolder, 'Notes'));
    await repository.apply(const CreateDocument('Library/Notes', 'Plan'));
    await vm.move('Library/Notes', engine);
    expect(File('$ws/$engine/Notes/Plan.md').existsSync(), isTrue);
    await vm.move('$engine/Notes', '$engine/Notes'); // into itself: nothing
    expect(Directory('$ws/$engine/Notes').existsSync(), isTrue);
  });

  test('a pod\'s section comes with its first document and goes with its last', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    bool harbor() => vm.sections.any((s) => s.root == har);
    expect(harbor(), isFalse);
    await repository.apply(const CreateDocument(har, 'Tides')); // from Harbor's own Library
    expect(show(vm).sublist(2, 4), ['[Harbor]', '  Tides']);

    // Shown, it takes what is dropped on its heading or its rows.
    await vm.move('$orb/Vision.md', har);
    expect(File('$ws/$har/Vision.md').existsSync(), isTrue);
    expect(show(vm).sublist(2, 5), ['[Harbor]', '  Tides', '  Vision']);

    // Its last documents moved out: the section goes; the cursor follows what moved.
    await vm.move('$har/Vision.md', orb);
    await vm.move('$har/Tides.md', libraryFolder);
    expect(harbor(), isFalse);
    expect(show(vm).take(3), ['[Workspace]', '  Tides', '[Orbit]']);
    expect(vm.cursor, 'Library/Tides.md');
    expect(vm.newTarget, libraryFolder);
    await repository.undo(); // back, and so is the section
    expect(show(vm).take(4), ['[Workspace]', '  (nothing)', '[Harbor]', '  Tides']);
  });

  test('pods can be hidden: the workspace\'s library alone, new things go there; remembered; shown again', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    expect((vm.hasPodSections, vm.showPods, vm.showProjects), (true, true, false)); // projects' are off at first
    expect(vm.sections.map((s) => s.owner), isNot(contains(LibraryOwner.project)));
    expect(vm.hasProjectSections, isTrue); // there to turn on
    vm.setShowProjects(true);
    expect(vm.sections.map((s) => s.owner).toSet(), contains(LibraryOwner.pod));
    vm.cursor = '$orb/Vision.md';
    vm.setShowPods(false);
    expect(vm.sections.map((s) => s.root), [libraryFolder]);
    expect(vm.hasPodSections, isTrue); // still there to show again
    expect((vm.cursor, vm.newTarget), (null, libraryFolder)); // the cursor was in a library now hidden
    expect(show(vm), ['[Workspace]', '  (nothing)']);
    // Another visit this session finds it as it was left.
    final again = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(again.dispose);
    expect(again.showPods, isFalse);
    again.setShowPods(true);
    expect(again.sections.length, greaterThan(1));
    // Projects' libraries alone can be hidden; a pod with nothing of its own then has no section.
    const engine = 'Pods/ORB/Projects/P-ORB-001/Library';
    expect(again.sections.map((s) => s.root), contains(engine));
    again.cursor = '$engine/Design.md';
    again.setShowProjects(false);
    expect(again.sections.map((s) => s.root), [libraryFolder, orb]);
    expect((again.cursor, again.hasProjectSections), (null, true));
    again.setShowProjects(true);
    // One pod's own Library is not affected.
    nav.memory.libraryShowsPods = false;
    final pod = LibraryViewModel(repository: repository, nav: nav, pod: 'ORB');
    addTearDown(pod.dispose);
    expect((pod.hasPodSections, pod.sections.single.root), (false, orb));
  });

  test('folded sections are remembered for the session; a folded pod hides its projects\'', () async {
    final (:repository, :nav, ws: _) = await opened.fixture();
    nav.memory.libraryShowsProjects = true; // off until asked for
    final vm = LibraryViewModel(repository: repository, nav: nav);
    vm.toggle(orb);
    expect(show(vm).skip(2), ['[Orbit] >']);
    vm.dispose();
    final again = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(again.dispose);
    expect(show(again).skip(2), ['[Orbit] >']);
    again.toggle(orb);
    expect(show(again).skip(2), ['[Orbit]', '  Vision', '  [P-ORB-001]', '    Design']);
    nav.reset();
    expect(nav.memory.collapsedLibrarySections, isEmpty);
  });

  test(
    'the keyboard: down and up through headings and rows; ← folds or goes to the parent; → unfolds; Enter',
    () async {
      final (:repository, :nav, ws: _) = await opened.fixture();
      nav.memory.libraryShowsProjects = true; // off until asked for
      final vm = LibraryViewModel(repository: repository, nav: nav);
      addTearDown(vm.dispose);
      vm.moveCursor(1);
      expect(vm.cursor, libraryFolder);
      vm.moveCursor(1);
      expect(vm.cursor, orb); // past the empty line
      vm.moveCursor(1);
      vm.moveCursor(1);
      vm.moveCursor(1);
      vm.moveCursor(1);
      vm.moveCursor(1); // the end: stays
      expect(vm.cursor, '$engine/Design.md');
      vm.fold(); // a document: to its section's heading
      expect(vm.cursor, engine);
      vm.fold(); // open: folds
      expect(show(vm).last, '  [P-ORB-001] >');
      vm.fold(); // folded: to the pod's
      expect(vm.cursor, orb);
      vm.unfold(); // open already: on to the next row
      expect(vm.cursor, '$orb/Vision.md');
      vm.moveCursor(1);
      vm.unfold(); // folded: opens
      expect(show(vm).last, '    Design');
      vm.activate(); // a heading: folds
      expect(show(vm).last, '  [P-ORB-001] >');
      vm.cursor = '$orb/Vision.md';
      vm.activate(); // a document: opens
      expect(nav.current, const DocTarget('$orb/Vision.md'));
    },
  );
}

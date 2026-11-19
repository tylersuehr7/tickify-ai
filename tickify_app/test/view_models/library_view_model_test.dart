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

  test('make a folder and a document in it (which opens); rename the folder (it stays open); trash; undo', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    repository.clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00Z'));
    final vm = LibraryViewModel(repository: repository, nav: nav);
    addTearDown(vm.dispose);
    expect(vm.rows, isEmpty);

    vm.startNew(libraryFolder, folder: true);
    expect(vm.rows.single, isA<DraftRow>());
    expect(await vm.commit('Notes'), isTrue);
    expect(Directory('$ws/Library/Notes').existsSync(), isTrue);
    expect(vm.draft, isNull);
    expect((vm.rows.single as EntryRow).entry.path, 'Library/Notes'); // empty, still listed

    vm.startNew('Library/Notes', folder: false);
    expect(await vm.commit('Plan'), isTrue);
    expect(File('$ws/Library/Notes/Plan.md').readAsStringSync(), contains('# Plan'));
    expect(nav.current, const DocTarget('Library/Notes/Plan.md')); // opened to write in
    expect(vm.rows.map((r) => (r as EntryRow).entry.name), ['Notes', 'Plan']); // Notes is open

    vm.startRename('Library/Notes');
    expect(await vm.commit('Planning'), isTrue);
    expect(Directory('$ws/Library/Planning').existsSync(), isTrue);
    expect(vm.rows.map((r) => (r as EntryRow).entry.path), ['Library/Planning', 'Library/Planning/Plan.md']);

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
    expect(vm.rows.length, 2);
  });

  test('a name already taken is refused and the field stays, saying why; a blank name or Esc leaves it', () async {
    final (:repository, :nav, ws: _) = await opened.fixture();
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
}

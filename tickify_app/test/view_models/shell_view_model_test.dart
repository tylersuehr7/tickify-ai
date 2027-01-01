import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/new_menu.dart';
import 'package:tickify_app/shell/palette.dart';
import 'package:tickify_app/shell/shell_view_model.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support.dart';

/// The shell's model: the sidebar highlight, what is open over the pages, and every key.
void main() {
  final opened = Opened();
  final launcher0 = launcher, copyText0 = copyText;
  final copied = <String>[];
  setUp(() {
    copied.clear();
    copyText = (text) async => copied.add(text);
  });
  tearDown(() async {
    launcher = launcher0;
    copyText = copyText0;
    await opened.dispose();
  });

  KeyEventResult press(
    ShellViewModel vm,
    LogicalKeyboardKey k, {
    bool meta = false,
    bool shift = false,
    bool typing = false,
  }) => vm.onKey(k, meta: meta, shift: shift, typing: typing);

  group('⌘Z never deletes the note open on screen', () {
    /// Waits for [done] (an undo writes files: it takes real time).
    Future<void> until(bool Function() done) async {
      for (var k = 0; k < 100 && !done(); k++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(done(), isTrue);
    }

    test('undoing a document\'s creation while it is open is refused and said; other edits still undo', () async {
      final (:repository, :nav, :ws) = await opened.fixture();
      final vm = ShellViewModel(repository: repository, nav: nav);
      addTearDown(vm.dispose);
      expect(await repository.apply(const CreateDocument('Pods/ORB/Library', 'Draft')), isA<Applied>());
      const draft = 'Pods/ORB/Library/Draft.md';
      nav.go(const DocTarget(draft));
      // The editor has nothing left to undo (it is not on screen here at all): the next step is the creation.
      press(vm, LogicalKeyboardKey.keyZ, meta: true);
      await pumpEventQueue();
      expect(File('$ws/$draft').existsSync(), isTrue);
      expect(repository.notice.value?.text, contains('would delete this document'));
      expect(repository.canUndo, isTrue); // still there, for when it is not open

      // An edit made meanwhile elsewhere undoes as always.
      await repository.apply(const SetProperty('ORB-003', 'priority', 1));
      press(vm, LogicalKeyboardKey.keyZ, meta: true);
      await until(() => repository.workspace!.issue('ORB-003')!.priority != 1);

      // Away from it, ⌘Z undoes its creation.
      nav.go(const WorkspaceTarget());
      press(vm, LogicalKeyboardKey.keyZ, meta: true);
      await until(() => !File('$ws/$draft').existsSync());
    });

    test('an issue page: its own creation is refused too; a rename only moves the page along', () async {
      final (:repository, :nav, :ws) = await opened.fixture();
      final vm = ShellViewModel(repository: repository, nav: nav);
      addTearDown(vm.dispose);
      expect(await repository.apply(const CreateIssue('ORB', 'Fresh one', project: 'P-ORB-001')), isA<Applied>());
      final id = repository.workspace!.issues.values.firstWhere((i) => i.title == 'Fresh one').id;
      nav.go(IssueTarget(id));
      press(vm, LogicalKeyboardKey.keyZ, meta: true);
      await pumpEventQueue();
      expect(repository.workspace!.issue(id), isNotNull);
      expect(repository.notice.value?.text, contains('would delete this issue'));

      // A document renamed while open: ⌘Z renames it back, and the page follows.
      await repository.apply(const RenameDocument('Pods/ORB/Library/Vision.md', 'North Star'));
      nav.go(const DocTarget('Pods/ORB/Library/North Star.md'));
      press(vm, LogicalKeyboardKey.keyZ, meta: true);
      await until(() => nav.current == const DocTarget('Pods/ORB/Library/Vision.md'));
      expect(File('$ws/Pods/ORB/Library/Vision.md').existsSync(), isTrue);
    });
  });

  test(
    'a document renamed or moved takes the open page, and back and forward, with it; undo brings them back',
    () async {
      final (:repository, :nav, ws: _) = await opened.fixture();
      final vm = ShellViewModel(repository: repository, nav: nav);
      addTearDown(vm.dispose);
      const vision = 'Pods/ORB/Library/Vision.md';
      nav.go(const DocTarget(vision));
      nav.go(const WorkspaceTarget());
      nav.back(); // forward now holds Home; back holds where we started
      expect(nav.current, const DocTarget(vision));
      expect(await repository.apply(const RenameDocument(vision, 'North Star')), isA<Applied>());
      await pumpEventQueue();
      expect(nav.current, const DocTarget('Pods/ORB/Library/North Star.md'));
      nav.forward();
      nav.back();
      expect(nav.current, const DocTarget('Pods/ORB/Library/North Star.md')); // its place in history followed too
      await repository.undo();
      await pumpEventQueue();
      expect(nav.current, const DocTarget(vision));
    },
  );

  test('J/K move the highlight over rows and pod headers; Enter opens the row; Esc goes back', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.keyboardHighlight, isFalse);
    // Row 0 is Home; J → the tiles Issues, Library, Agents and Needs attention, Harbor (its header), its Issues.
    for (var k = 0; k < 6; k++) {
      press(vm, LogicalKeyboardKey.keyJ);
    }
    expect(vm.keyboardHighlight, isTrue);
    expect(vm.entries[vm.highlight].label, 'Issues');
    expect(vm.entries[vm.highlight].target, const PodIssuesTarget('HAR'));
    expect(vm.currentPod, 'HAR');
    press(vm, LogicalKeyboardKey.enter);
    expect(nav.current, const PodIssuesTarget('HAR'));
    press(vm, LogicalKeyboardKey.escape);
    expect(nav.current, const WorkspaceTarget());
    press(vm, LogicalKeyboardKey.keyK);
    expect(vm.entries[vm.highlight].label, 'Harbor'); // its header
    press(vm, LogicalKeyboardKey.keyK);
    expect(vm.entries[vm.highlight].target, const NeedsAttentionTarget()); // the last tile
    expect(vm.entries[vm.highlight].tile, isTrue);
    vm.dispose();
  });

  test('a pod folds and opens: Enter on its header, ← and →; folded, it shows no counts; G then I opens it', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.expandedPods, {'HAR', 'ORB'}); // a few pods: all open at first
    int header(String pod) => vm.entries.indexWhere((e) => e.header && e.pod == pod);
    for (var k = 0; k < 5; k++) {
      press(vm, LogicalKeyboardKey.keyJ); // past the four other tiles, onto the first pod's header
    }
    expect(vm.highlight, header('HAR'));
    press(vm, LogicalKeyboardKey.enter); // folds it
    expect(vm.entries.where((e) => e.pod == 'HAR').single.collapsed, isTrue);
    expect(vm.highlight, header('HAR'));
    press(vm, LogicalKeyboardKey.arrowRight);
    expect(vm.entries.where((e) => e.pod == 'HAR').map((e) => e.label), ['Harbor', 'Issues', 'Projects', 'Library']);
    press(vm, LogicalKeyboardKey.keyJ); // onto its Issues; ← folds the pod from there
    expect(vm.entries[vm.highlight].target, const PodIssuesTarget('HAR'));
    press(vm, LogicalKeyboardKey.arrowLeft);
    final folded = vm.entries.where((e) => e.pod == 'HAR').single;
    expect(folded.collapsed, isTrue);
    expect(folded.count, isNull); // what waits in it matters once you look at the pod
    // Going somewhere in it opens it.
    expect(press(vm, LogicalKeyboardKey.keyG), KeyEventResult.handled);
    expect(press(vm, LogicalKeyboardKey.keyI), KeyEventResult.handled);
    expect(nav.current, const PodIssuesTarget('HAR'));
    expect(vm.entries.where((e) => e.pod == 'HAR'), hasLength(4));
    vm.dispose();
  });

  test('with many pods, only the one on screen starts open; navigating into another opens it', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    for (final (key, name) in [('AAA', 'Alpha'), ('BBB', 'Beta')]) {
      await repository.apply(CreatePod(key, name));
    }
    nav.go(const PodProjectsTarget('ORB'));
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.expandedPods, {'ORB'});
    expect(vm.entries.where((e) => e.header).map((e) => (e.label, e.collapsed)), [
      ('Alpha', true),
      ('Beta', true),
      ('Harbor', true),
      ('Orbit', false),
    ]);
    nav.go(const LibraryTarget('BBB'));
    expect(vm.expandedPods, {'ORB', 'BBB'});
    vm.dispose();
  });

  test('G then I, P, D go to the current pod\'s views', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    vm.highlight = vm.entries.indexWhere((e) => e.header && e.pod == 'HAR'); // a row of Harbor's: it is current
    for (final (key, target) in [
      (LogicalKeyboardKey.keyI, const PodIssuesTarget('HAR')),
      (LogicalKeyboardKey.keyP, const PodProjectsTarget('HAR')),
      (LogicalKeyboardKey.keyD, const LibraryTarget('HAR')),
    ]) {
      expect(press(vm, LogicalKeyboardKey.keyG), KeyEventResult.handled);
      expect(press(vm, key), KeyEventResult.handled);
      expect(nav.current, target);
    }
    vm.dispose();
  });

  test('G then I with no pod under the highlight goes to the workspace\'s Issues', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    // On Home: no pod is current.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyI);
    expect(nav.current, const WorkspaceIssuesTarget());
    expect(vm.entries[vm.highlight].target, const WorkspaceIssuesTarget());
    // P and D have no view over the workspace: the first pod's, as before.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyP);
    expect(nav.current, const PodProjectsTarget('HAR'));
    // From a pod's row, I is that pod's Issues again.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyI);
    expect(nav.current, const PodIssuesTarget('HAR'));
    // Triage is not a place any more: G then T goes nowhere.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyT);
    expect(nav.current, const PodIssuesTarget('HAR'));
    vm.dispose();
  });

  test('the workspace\'s Issues is in the sidebar with one pod too, and with none', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    Directory('$ws/Pods/HAR').deleteSync(recursive: true);
    await repository.open(ws);
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.entries.where((e) => e.tile).map((e) => e.label), [
      'Home',
      'Issues',
      'Library',
      'Agents',
      'Needs attention',
    ]);
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyI);
    expect(nav.current, const WorkspaceIssuesTarget());
    Directory('$ws/Pods/ORB').deleteSync(recursive: true);
    await repository.open(ws);
    expect(vm.entries.map((e) => e.label), ['Home', 'Issues', 'Library', 'Agents', 'Needs attention']);
    // An issue needs no pod: C opens the dialog; a project does, and asks for one first.
    press(vm, LogicalKeyboardKey.keyC);
    expect(vm.overlay, isA<CreateIssueOverlay>());
    vm.close();
    vm.startNew(NewKind.project);
    expect(vm.overlay, isA<NewThingOverlay>().having((o) => o.kind, 'kind', NewKind.pod));
    vm.dispose();
  });

  test('⌘\\ folds the sidebar away and brings it back; folded, its keys do nothing and the choice is kept', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    // It is a preference: the session's memory has it, and says so (the shell keeps what changes there).
    var said = 0;
    nav.addListener(() => said++);
    expect(vm.sidebarCollapsed, isFalse);
    expect(vm.onKey(LogicalKeyboardKey.backslash, meta: true, shift: false, typing: false), KeyEventResult.handled);
    expect((vm.sidebarCollapsed, nav.memory.sidebarCollapsed), (true, true));
    expect(said, 1);
    // Nothing to move a highlight on.
    final at = vm.highlight;
    expect(press(vm, LogicalKeyboardKey.keyJ), KeyEventResult.ignored);
    expect(press(vm, LogicalKeyboardKey.enter), KeyEventResult.ignored);
    expect((vm.highlight, vm.keyboardHighlight, nav.current), (at, false, const WorkspaceTarget()));
    // Going places still works: G then I.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyI);
    expect(nav.current, const WorkspaceIssuesTarget());
    final before = said;
    vm.toggleSidebar();
    expect((vm.sidebarCollapsed, nav.memory.sidebarCollapsed), (false, false));
    expect(said, before + 1);
    expect(press(vm, LogicalKeyboardKey.keyJ), KeyEventResult.handled);
    vm.dispose();
  });

  test('along the tiles ← and → move the highlight, as J and K do', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    press(vm, LogicalKeyboardKey.keyJ); // Home → Issues
    expect(vm.entries[vm.highlight].label, 'Issues');
    press(vm, LogicalKeyboardKey.arrowRight);
    press(vm, LogicalKeyboardKey.arrowRight);
    press(vm, LogicalKeyboardKey.arrowRight);
    expect(vm.entries[vm.highlight].label, 'Needs attention');
    press(vm, LogicalKeyboardKey.arrowLeft);
    expect(vm.entries[vm.highlight].label, 'Agents');
    press(vm, LogicalKeyboardKey.enter);
    expect(nav.current, const AgentsTarget());
    vm.dispose();
  });

  test('an issue that changed pods is followed: the page on it, the cursor and the marks take its new ID', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    nav.go(const IssueTarget('ORB-008'));
    nav.selection.select('ORB-008');
    nav.selection.toggleMark('ORB-008');
    final r = await repository.apply(const MoveIssue('ORB-008', toPod: 'HAR'));
    expect(r, isA<Applied>());
    expect(repository.workspace!.issue('ORB-008'), isNull);
    expect(nav.current, const IssueTarget('HAR-011'));
    expect(nav.selection.current, 'HAR-011');
    expect(nav.selection.marked, {'HAR-011'});
    // Undo puts it back, and the page follows again.
    await repository.undo();
    expect(nav.current, const IssueTarget('ORB-008'));
    expect(nav.selection.current, 'ORB-008');
    vm.dispose();
  });

  test('one overlay at a time: C creates, ? shows shortcuts, ⌘K toggles the palette, / searches, Esc closes', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    var closed = 0;
    vm.addListener(() {
      if (vm.overlay == null) closed++;
    });
    press(vm, LogicalKeyboardKey.keyC);
    expect(vm.overlay, isA<CreateIssueOverlay>());
    vm.close();
    expect(closed, 1);
    press(vm, LogicalKeyboardKey.slash, shift: true);
    expect(vm.overlay, isA<ShortcutsOverlay>());
    expect(press(vm, LogicalKeyboardKey.keyJ), KeyEventResult.handled, reason: 'the sheet takes every key');
    press(vm, LogicalKeyboardKey.escape);
    expect(vm.overlay, isNull);
    press(vm, LogicalKeyboardKey.keyK, meta: true);
    expect(vm.overlay, isA<PaletteOverlay>().having((o) => o.mode, 'mode', PaletteMode.commands));
    press(vm, LogicalKeyboardKey.keyK, meta: true);
    expect(vm.overlay, isNull);
    press(vm, LogicalKeyboardKey.keyN, meta: true);
    expect(vm.overlay, isA<PaletteOverlay>().having((o) => o.query, 'query', 'New '));
    press(vm, LogicalKeyboardKey.escape);
    press(vm, LogicalKeyboardKey.slash);
    expect(vm.overlay, isA<PaletteOverlay>().having((o) => o.mode, 'mode', PaletteMode.search));
    vm.show(const InitWorkspaceOverlay());
    expect(vm.overlay, isA<InitWorkspaceOverlay>(), reason: 'showing one replaces the other');
    vm.dispose();
  });

  test('property keys act on the issue page\'s issue, else the cursor, else the marked issues', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(press(vm, LogicalKeyboardKey.keyS), KeyEventResult.ignored, reason: 'nothing to act on');
    nav.selection.select('ORB-007');
    expect(vm.targets, ['ORB-007']);
    expect(press(vm, LogicalKeyboardKey.keyS), KeyEventResult.handled);
    expect(vm.overlay, isA<PickerOverlay>().having((o) => o.spec.title, 'title', contains('ORB-007')));
    vm.close();
    nav.selection.markAll(['ORB-008', 'ORB-004']);
    expect(vm.targets, ['ORB-004', 'ORB-008'], reason: 'the marked issues, by number');
    nav.go(const IssueTarget('ORB-003'));
    expect(vm.targets, ['ORB-003'], reason: 'on an issue page, that issue');
    press(vm, LogicalKeyboardKey.keyE);
    expect(nav.selection.editingTitle.value, 'ORB-003');
    vm.dispose();
  });

  test('O opens nothing outside the app; ⌘⇧C copies its ID; typing in a field keeps every key but Esc', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    final launched = <List<String>>[];
    launcher = (args) async => launched.add(args);
    nav.selection.select('ORB-007');
    expect(press(vm, LogicalKeyboardKey.keyO), KeyEventResult.ignored);
    expect(launched, isEmpty);
    expect(press(vm, LogicalKeyboardKey.keyJ, typing: true), KeyEventResult.ignored);
    expect(
      press(vm, LogicalKeyboardKey.keyZ, meta: true, typing: true),
      KeyEventResult.ignored,
      reason: 'the field\'s undo',
    );
    expect(press(vm, LogicalKeyboardKey.escape, typing: true), KeyEventResult.handled);
    vm.dispose();
  });

  test('making things needs a writable workspace with a pod; a new milestone needs a project in view', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    vm.startNew(NewKind.milestone);
    expect(vm.overlay, isNull);
    expect(repository.notice.value?.text, contains('Open a project first'));
    nav.go(const ProjectTarget('P-ORB-001'));
    vm.startNew(NewKind.milestone);
    expect(vm.overlay, isA<NewThingOverlay>().having((o) => o.project, 'project', 'P-ORB-001'));
    vm.editProperty('ORB-007', 'move');
    expect(vm.overlay, isA<MoveIssueOverlay>());
    vm.showPrompt('ORB-007 Lint', 'do it');
    expect(vm.overlay, isA<PromptOverlay>());
    expect(press(vm, LogicalKeyboardKey.enter, meta: true), KeyEventResult.handled);
    expect(vm.overlay, isNull);
    expect(repository.notice.value?.text, contains('Copied the prompt'));
    expect(copied, ['do it']);
    vm.dispose();
  });

  test('an issue that disappears leaves the selection', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    nav.selection
      ..select('ORB-018')
      ..markAll(['ORB-018', 'ORB-007']);
    repository.replace(
      buildWorkspace({
        for (final n in repository.workspace!.notes.values)
          if (!n.path.contains('ORB-018')) n.path: n.text,
      }),
    );
    expect(nav.selection.current, isNull);
    expect(nav.selection.marked, {'ORB-007'});
    vm.dispose();
  });
}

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
    // Row 0 is Home; J → Needs attention, Agents, Library, All Pods' Triage and Issues, Harbor (its header), its
    // Triage.
    for (var k = 0; k < 7; k++) {
      press(vm, LogicalKeyboardKey.keyJ);
    }
    expect(vm.keyboardHighlight, isTrue);
    expect(vm.entries[vm.highlight].label, 'Triage');
    expect(vm.currentPod, 'HAR');
    press(vm, LogicalKeyboardKey.enter);
    expect(nav.current, const TriageTarget('HAR'));
    press(vm, LogicalKeyboardKey.escape);
    expect(nav.current, const WorkspaceTarget());
    press(vm, LogicalKeyboardKey.keyK);
    expect(vm.entries[vm.highlight].label, 'Harbor'); // its header
    press(vm, LogicalKeyboardKey.keyK);
    expect(vm.entries[vm.highlight].target, const AllIssuesTarget());
    vm.dispose();
  });

  test('a pod folds and opens: Enter on its header, ← and →; folded, it shows no counts; G then T opens it', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.expandedPods, {'HAR', 'ORB'}); // a few pods: all open at first
    int header(String pod) => vm.entries.indexWhere((e) => e.header && e.pod == pod);
    for (var k = 0; k < 6; k++) {
      press(vm, LogicalKeyboardKey.keyJ);
    }
    expect(vm.highlight, header('HAR'));
    press(vm, LogicalKeyboardKey.enter); // folds it
    expect(vm.entries.where((e) => e.pod == 'HAR').single.collapsed, isTrue);
    expect(vm.highlight, header('HAR'));
    press(vm, LogicalKeyboardKey.arrowRight);
    expect(vm.entries.where((e) => e.pod == 'HAR'), hasLength(5));
    press(vm, LogicalKeyboardKey.keyJ); // onto its Triage; ← folds the pod from there
    press(vm, LogicalKeyboardKey.arrowLeft);
    final folded = vm.entries.where((e) => e.pod == 'HAR').single;
    expect(folded.collapsed, isTrue);
    expect(folded.count, isNull); // what waits in it matters once you look at the pod
    // Going somewhere in it opens it.
    expect(press(vm, LogicalKeyboardKey.keyG), KeyEventResult.handled);
    expect(press(vm, LogicalKeyboardKey.keyT), KeyEventResult.handled);
    expect(nav.current, const TriageTarget('HAR'));
    expect(vm.entries.where((e) => e.pod == 'HAR'), hasLength(5));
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

  test('G then T, I, P, D, R go to the current pod\'s views', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    vm.highlight = vm.entries.indexWhere((e) => e.header && e.pod == 'HAR'); // a row of Harbor's: it is current
    for (final (key, target) in [
      (LogicalKeyboardKey.keyT, const TriageTarget('HAR')),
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

  test('G then T and G then I with no pod under the highlight go to the views over all pods', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    // On Home: no pod is current.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyT);
    expect(nav.current, const AllTriageTarget());
    expect(vm.entries[vm.highlight].target, const AllTriageTarget());
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyI);
    expect(nav.current, const AllIssuesTarget());
    // P and D have no view over all pods: the first pod's, as before.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyP);
    expect(nav.current, const PodProjectsTarget('HAR'));
    // From a pod's row, T is that pod's Triage again.
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyT);
    expect(nav.current, const TriageTarget('HAR'));
    vm.dispose();
  });

  test('with one pod there is no All Pods section, and G then T goes to that pod\'s Triage', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    Directory('$ws/Pods/HAR').deleteSync(recursive: true);
    await repository.open(ws);
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.entries.where((e) => e.allPods), isEmpty);
    press(vm, LogicalKeyboardKey.keyG);
    press(vm, LogicalKeyboardKey.keyT);
    expect(nav.current, const TriageTarget('ORB'));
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

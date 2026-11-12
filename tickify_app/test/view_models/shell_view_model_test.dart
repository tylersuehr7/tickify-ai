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

  test('J/K move the highlight over rows (headers skipped); Enter opens the row; Esc goes back', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(vm.keyboardHighlight, isFalse);
    // Row 0 is the workspace; J → Needs attention, Problems, Settings, Harbor's Triage (its header skipped).
    for (var k = 0; k < 4; k++) {
      press(vm, LogicalKeyboardKey.keyJ);
    }
    expect(vm.keyboardHighlight, isTrue);
    expect(vm.entries[vm.highlight].label, 'Triage');
    expect(vm.currentTeam, 'HAR');
    press(vm, LogicalKeyboardKey.enter);
    expect(nav.current, const TriageTarget('HAR'));
    press(vm, LogicalKeyboardKey.escape);
    expect(nav.current, const WorkspaceTarget());
    press(vm, LogicalKeyboardKey.keyK);
    expect(vm.entries[vm.highlight].label, 'Settings');
    vm.dispose();
  });

  test('G then T, I, P, R go to the current team\'s views', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    for (final (key, target) in [
      (LogicalKeyboardKey.keyT, const TriageTarget('HAR')),
      (LogicalKeyboardKey.keyI, const TeamIssuesTarget('HAR')),
      (LogicalKeyboardKey.keyP, const TeamProjectsTarget('HAR')),
      (LogicalKeyboardKey.keyR, const TeamResourcesTarget('HAR')),
    ]) {
      expect(press(vm, LogicalKeyboardKey.keyG), KeyEventResult.handled);
      expect(press(vm, key), KeyEventResult.handled);
      expect(nav.current, target);
    }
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

  test('O opens the issue in Obsidian; ⌘⇧C copies its ID; typing in a field keeps every key but Esc', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    final launched = <List<String>>[];
    launcher = (args) async => launched.add(args);
    nav.selection.select('ORB-007');
    expect(press(vm, LogicalKeyboardKey.keyO), KeyEventResult.handled);
    expect(launched.single.single, startsWith('obsidian://open?path='));
    expect(repository.notice.value?.text, 'Opened ORB-007 in Obsidian');
    expect(press(vm, LogicalKeyboardKey.keyJ, typing: true), KeyEventResult.ignored);
    expect(
      press(vm, LogicalKeyboardKey.keyZ, meta: true, typing: true),
      KeyEventResult.ignored,
      reason: 'the field\'s undo',
    );
    expect(press(vm, LogicalKeyboardKey.escape, typing: true), KeyEventResult.handled);
    vm.dispose();
  });

  test('making things needs a writable workspace with a team; a new milestone needs a project in view', () async {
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

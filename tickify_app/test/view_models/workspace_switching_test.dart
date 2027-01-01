import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/workspace_watcher.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell_view_model.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';
import 'support.dart';

/// Switching and closing workspaces (the workspace menu and the palette), and the watcher following along.
void main() {
  final opened = Opened();
  tearDown(opened.dispose);

  /// [path] as the repository keeps it: symlinks resolved (/var is /private/var on macOS).
  String real(String path) => Directory(path).resolveSymbolicLinksSync();

  test('the other recent workspaces are offered; switching starts over at the new one\'s Home', () async {
    final (:repository, :nav, ws: a) = await opened.fixture();
    final b = opened.temp(copyFixture());
    final vm = ShellViewModel(repository: repository, nav: nav);
    await vm.switchWorkspace(b);
    expect(repository.root, real(b));
    expect(vm.otherWorkspaces, [real(a)]);

    nav.go(const SettingsTarget());
    nav.selection.select('ORB-007');
    nav.memory.scrollOffsets['issues:ORB'] = 120;
    await vm.switchWorkspace(real(a));
    expect(repository.root, real(a));
    expect(nav.current, const WorkspaceTarget());
    expect(nav.canGoBack, isFalse);
    expect(nav.selection.current, isNull);
    expect(nav.memory.scrollOffsets, isEmpty);
    expect(vm.otherWorkspaces, [real(b)]);
    vm.dispose();
  });

  test('a folder that cannot be opened is reported, and the open workspace stays where it was', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    nav.go(const SettingsTarget());
    await vm.switchWorkspace('${Directory.systemTemp.path}/tks_no_such_folder');
    expect(repository.notice.value?.error, isTrue);
    expect(repository.root, real(ws));
    expect(nav.current, const SettingsTarget());
    vm.dispose();
  });

  test('closing: nothing is open, the Start view shows, the next launch starts there; it stays a recent one', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = ShellViewModel(repository: repository, nav: nav);
    expect(repository.recents.last(), real(ws));
    await repository.apply(const SetProperty('ORB-007', 'priority', 1));
    expect(repository.canUndo, isTrue);
    nav.go(const SettingsTarget());

    vm.closeWorkspace();
    expect(repository.root, isNull);
    expect(repository.workspace, isNull);
    expect(repository.problems, isNull);
    expect(repository.canUndo, isFalse);
    expect(vm.atStart, isTrue);
    expect(nav.current, const WorkspaceTarget());
    expect(repository.recents.last(), isNull);
    expect(repository.recents.roots(), [real(ws)]);
    vm.dispose();
  });

  test('the watcher follows the open workspace: it moves when another opens and stops when it closes', () async {
    final (:repository, :nav, ws: a) = await opened.fixture();
    final watching = OpenWorkspaceWatcher(repository, reconcileEvery: null);
    final first = watching.watcher;
    expect(first, isNotNull);

    final b = opened.temp(copyFixture());
    await repository.open(b);
    expect(watching.watcher, isNot(same(first)));
    await Future<void>.delayed(const Duration(milliseconds: 300)); // let FSEvents settle

    // A change in the workspace opened second shows up.
    final path = repository.workspace!.issue('ORB-007')!.path;
    final changed = Completer<void>();
    void listener() {
      if ((repository.workspace?.notes[path]?.text ?? '').contains('tks-marker') && !changed.isCompleted) {
        changed.complete();
      }
    }

    repository.addListener(listener);
    final file = File('${real(b)}/$path');
    file.writeAsStringSync('${file.readAsStringSync()}\ntks-marker\n');
    await changed.future.timeout(const Duration(seconds: 5));
    repository.removeListener(listener);

    repository.close();
    expect(watching.watcher, isNull);
    await watching.dispose();
  });
}

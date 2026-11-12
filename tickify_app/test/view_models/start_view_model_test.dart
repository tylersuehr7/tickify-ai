import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/start/start_view_model.dart';

import '../support/fixture.dart';
import 'support.dart';

/// The Start view's model: opening, creating, recents, Settings, keys.
void main() {
  final opened = Opened();
  final pickFolder0 = pickFolder, pickNewFolder0 = pickNewFolder;
  tearDown(() async {
    pickFolder = pickFolder0;
    pickNewFolder = pickNewFolder0;
    await opened.dispose();
  });

  StartViewModel fresh({VoidCallback? onCreated}) {
    final support = opened.temp(Directory.systemTemp.createTempSync('tks_support_').path);
    return StartViewModel(
      repository: opened.track(WorkspaceRepository(supportDir: support)..userName = 'Tyler'),
      nav: Nav(),
      onCreated: onCreated ?? () {},
    );
  }

  test('opening a folder: a workspace goes to the home, a plain folder is offered for conversion', () async {
    final vm = fresh();
    final ws = opened.temp(copyFixture());
    pickFolder = () async => ws;
    await vm.pickAndOpen();
    expect(vm.repository.root, isNotNull);
    expect(vm.nav.current, const WorkspaceTarget());
    expect(vm.folderToConvert, isNull);
    expect(vm.recent, [vm.repository.root]);
    final plain = opened.temp(Directory.systemTemp.createTempSync('tks_plain_').path);
    await vm.open(plain);
    expect(vm.folderToConvert, p.basename(plain));
    expect(vm.recent, [Directory(ws).resolveSymbolicLinksSync()], reason: 'the plain folder is not a recent workspace');
    expect(vm.error, isNull);
  });

  test('creating a workspace makes the folder one and moves on; a bad place is an error', () async {
    var created = 0;
    final vm = fresh(onCreated: () => created++);
    final parent = opened.temp(Directory.systemTemp.createTempSync('tks_new_').path);
    final dir = p.join(parent, 'Side');
    pickNewFolder = () async => dir;
    await vm.pickAndCreate();
    expect(created, 1);
    expect(File('$dir/README.md').readAsStringSync(), contains('type: workspace'));
    expect(vm.repository.workspace!.info.writable, isTrue);
    expect(vm.repository.notice.value?.text, 'Side is ready. Make its first team.');
    final file = File(p.join(Directory.systemTemp.path, 'tks_a_file'))..writeAsStringSync('');
    opened.temp(file.path);
    pickNewFolder = () async => file.path;
    await vm.pickAndCreate();
    expect(vm.error, contains('is a file'));
    expect(created, 1);
    pickNewFolder = () async => null;
    await vm.pickAndCreate(); // cancelled: nothing happens
    expect(vm.error, contains('is a file'));
  });

  test('forgetting a recent workspace, and Settings', () async {
    final vm = fresh();
    final ws = opened.temp(copyFixture());
    await vm.open(ws);
    var notified = 0;
    vm.repository.recents.addListener(() => notified++);
    vm.forget(vm.repository.root!);
    expect(vm.recent, isEmpty);
    expect(notified, 1);
    expect(vm.settingsOpen, isFalse);
    expect(vm.onKey(LogicalKeyboardKey.comma, meta: true), KeyEventResult.handled);
    expect(vm.settingsOpen, isTrue);
    expect(vm.onKey(LogicalKeyboardKey.keyO, meta: true), KeyEventResult.ignored, reason: 'not while Settings is open');
    expect(vm.onKey(LogicalKeyboardKey.escape, meta: false), KeyEventResult.handled);
    expect(vm.settingsOpen, isFalse);
    expect(vm.onKey(LogicalKeyboardKey.keyZ, meta: true), KeyEventResult.ignored);
  });
}

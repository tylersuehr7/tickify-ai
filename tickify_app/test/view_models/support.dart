// A repository open on a copy of the fixture, for view-model tests (no widgets).
import 'dart:io';

import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/nav.dart';

import '../support/fixture.dart';

/// The repositories and temp folders a test made, cleaned up together: a repository's background work (the search
/// index, lint) is waited for before its folders go, or it would fail after the test ended.
class Opened {
  final _temps = <String>[];
  final _repositories = <WorkspaceRepository>[];

  /// Opens a fresh copy of the fixture.
  Future<({WorkspaceRepository repository, Nav nav, String ws})> fixture() async {
    final ws = copyFixture();
    final support = Directory.systemTemp.createTempSync('tks_support_').path;
    _temps
      ..add(ws)
      ..add(support);
    final repository = WorkspaceRepository(supportDir: support)..userName = 'Tyler';
    _repositories.add(repository);
    await repository.open(ws);
    await repository.problemsReady;
    await repository.searchSynced;
    return (repository: repository, nav: Nav(), ws: ws);
  }

  /// A repository the test made itself, to wait for and close at the end.
  WorkspaceRepository track(WorkspaceRepository r) {
    _repositories.add(r);
    return r;
  }

  /// A folder to delete at the end.
  String temp(String path) {
    _temps.add(path);
    return path;
  }

  /// Waits for background work, closes the repositories and deletes the folders.
  Future<void> dispose() async {
    for (final r in _repositories) {
      // The pending lint run is waited for, not dropped: an editor that saves as its test ends is done by then.
      await r.searchSynced;
      await r.problemsReady;
      await r.stopBackgroundWork();
      r.dispose();
    }
    _repositories.clear();
    for (final t in _temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
      if (File(t).existsSync()) File(t).deleteSync();
    }
    _temps.clear();
  }
}

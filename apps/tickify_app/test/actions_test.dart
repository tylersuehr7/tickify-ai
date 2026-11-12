import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/widgets.dart';
import 'package:tickify_app/data/cli_install.dart';
import 'package:tickify_app/data/platform.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'picker_test.dart' show Recorder, filesOf;
import 'support/fixture.dart';

final repo = '${Directory.current.path}/../..';
final fixed = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));

/// The fixable rules and the lint fixture each fixes (as in core's fix_test).
const fixable = {
  'filename-mismatch': 'filename-mismatch',
  'h1-mismatch': 'h1-mismatch',
  'header-line-mismatch': 'header-line-mismatch',
  'header-line-missing': 'header-line-missing',
  'updated-stale': 'updated-stale',
  'yaml-unquoted-link': 'yaml-unquoted-link',
  'claim-stale': 'claim-stale',
  'claim-invalid': 'claim-invalid',
  'claim-incomplete': 'claim-incomplete',
  'triage-milestone': 'triage-milestone',
  'blocker-canceled': 'blocker-canceled',
  'link-case': 'link-case',
  'link-unresolved': 'link-unresolved-renamed',
};

/// Writes the lint fixture for [source] (the _base tree plus the fail overlay) into a new folder.
String lintCase(String source) {
  final dir = Directory.systemTemp.createTempSync('tks_lint_').path;
  final base = filesOf('$repo/fixtures/lint/_base');
  final failDir = Directory('$repo/fixtures/lint/$source/fail');
  final over = filesOf(
    failDir.existsSync() ? failDir.path : '$repo/packages/tickify_core/test/goldens/fixes/$source/overlay',
  );
  for (final p in (over.remove('_delete.txt') ?? '').split('\n').where((l) => l.isNotEmpty)) {
    base.remove(p);
  }
  for (final MapEntry(:key, :value) in {...base, ...over}.entries) {
    File('$dir/$key')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(value);
  }
  return dir;
}

void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });
  String temp(String Function() make) {
    final t = make();
    temps.add(t);
    return t;
  }

  String support() => temp(() => Directory.systemTemp.createTempSync('tks_support_').path);

  Future<(Recorder, Nav)> pumpShell(WidgetTester tester, String ws, NavTarget at) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final rec = Recorder(support())
      ..clock = fixed
      ..lintDelay = const Duration(hours: 1);
    await tester.runAsync(() async {
      await rec.open(ws);
      await rec.problemsReady;
    });
    final nav = Nav()..go(at);
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();
    return (rec, nav);
  }

  testWidgets('every fixable lint problem is fixed from the Problems view: the M2 fix golden, then undone', (
    tester,
  ) async {
    for (final MapEntry(key: code, value: source) in fixable.entries) {
      final ws = temp(() => lintCase(source));
      final (rec, _) = await pumpShell(tester, ws, const ProblemsTarget());
      final problems = rec.problems!.where((p) => p.code == code).toList();
      expect(problems, isNotEmpty, reason: code);
      for (final p in problems) {
        final row = find.byKey(ValueKey('problem-${p.path}-${p.code}-${p.line}'));
        await tester.ensureVisible(row);
        await tester.tap(find.descendant(of: row, matching: find.byType(TButton)));
        await tester.pump();
      }
      expect(rec.edits, hasLength(problems.length), reason: code);
      final edits = List.of(rec.edits);
      await tester.runAsync(() async {
        await rec.search?.close();
        final dir = temp(() => lintCase(source));
        final c = WorkspaceRepository(supportDir: support())
          ..clock = fixed
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        final before = filesOf(dir);
        for (final e in edits) {
          expect(await c.apply(e), isA<Applied>(), reason: '$code $e');
        }
        final after = filesOf(dir);
        final changed = {
          for (final MapEntry(:key, :value) in after.entries)
            if (before[key] != value) key: value,
        };
        expect(changed, filesOf('$repo/packages/tickify_core/test/goldens/fixes/$source/after'), reason: code);
        expect(lint(c.workspace!, now: fixed.now()).where((p) => p.code == code), isEmpty, reason: code);
        for (var k = 0; k < edits.length; k++) {
          expect(await c.undo(), isA<Applied>(), reason: '$code undo');
        }
        expect(filesOf(dir), before, reason: '$code undo bytes');
        await c.search?.close();
      });
    }
  });

  testWidgets('O opens the issue in Obsidian; Cmd+Shift+C copies its ID', (tester) async {
    final launched = <List<String>>[];
    final saved = launcher;
    launcher = (args) async => launched.add(args);
    addTearDown(() => launcher = saved);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    final ws = temp(copyFixture);
    final (rec, _) = await pumpShell(tester, ws, const IssueTarget('ORB-007'));
    await tester.sendKeyEvent(LogicalKeyboardKey.keyO);
    await tester.pumpAndSettle();
    expect(launched.single.single, startsWith('obsidian://open?path='));
    expect(
      Uri.decodeComponent(launched.single.single.substring('obsidian://open?path='.length)),
      '${rec.root}/${rec.workspace!.issue('ORB-007')!.path}',
    );
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pumpAndSettle();
    expect(copied, 'ORB-007');
    expect(find.byKey(const ValueKey('create')), findsNothing); // Cmd+Shift+C is not C
    await tester.runAsync(() async => rec.search?.close());
  });

  test('Install Command Line Tool links the bundled tickify, and never replaces someone else\'s', () {
    final root = temp(() => Directory.systemTemp.createTempSync('tks_install_').path);
    final bundled = '$root/App.app/Contents/Resources/tickify';
    File(bundled)
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('#!/bin/sh\necho tickify\n');
    expect(bundledCli('$root/App.app/Contents/MacOS/App'), bundled);
    expect(bundledCli('$root/Other.app/Contents/MacOS/App'), isNull);
    final env = {'HOME': root, 'PATH': '/usr/bin:/bin'};
    final first = installCli(bundled: bundled, env: env);
    expect(first, isA<Installed>().having((r) => r.onPath, 'onPath', isFalse));
    expect(Link('$root/.local/bin/tickify').targetSync(), bundled);
    expect(describeInstall(first), contains('Add $root/.local/bin to your PATH'));
    expect(installCli(bundled: bundled, env: env), isA<AlreadyInstalled>());
    // Someone else's tickify (a repo build, a copy) stays.
    final other = '$root/elsewhere';
    Directory(other).createSync();
    Link('$other/tickify').createSync('/opt/repo/build/tickify');
    final r = installCli(bundled: bundled, binDir: other, env: env);
    expect(r, isA<Occupied>().having((o) => o.existing, 'existing', '/opt/repo/build/tickify'));
    expect(Link('$other/tickify').targetSync(), '/opt/repo/build/tickify');
    File('$root/plain/tickify')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync('x');
    expect(installCli(bundled: bundled, binDir: '$root/plain', env: env), isA<Occupied>());
    expect(installCli(bundled: null, env: env), isA<NotBundled>());
    final onPath = installCli(
      bundled: bundled,
      binDir: '$root/bin2',
      env: {'HOME': root, 'PATH': '$root/bin2:/usr/bin'},
    );
    expect(onPath, isA<Installed>().having((r) => r.onPath, 'onPath', isTrue));
  });
}

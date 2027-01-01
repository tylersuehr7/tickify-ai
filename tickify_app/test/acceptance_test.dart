// M5 acceptance (TAI-059, PRD ED-0): every row of the PRD UI → Markdown table is driven through the app and matches
// the M2 golden byte for byte. Most rows are in the feature tests (named below); this file drives the rest and keeps
// the account: every M2 golden is either covered by a UI test or excluded with a reason, so a new golden fails here
// until someone decides.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/shell/main_views.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_app/shell/shell.dart';
import 'package:tickify_core/tickify_core.dart';

import 'picker_test.dart' show Recorder, filesOf;
import 'support/fixture.dart';
import 'support/pump.dart';

final goldens = '${Directory.current.path}/../tickify_core/test/goldens';

/// Goldens driven through the UI, by the test that does it.
const covered = {
  // picker_test: each picker's row of the table.
  'edits/status-change': 'picker_test', 'edits/priority-change-syncs-header': 'picker_test',
  'edits/milestone-change-syncs-header': 'picker_test', 'edits/parent-set-by-id': 'picker_test',
  'edits/parent-clear': 'picker_test', 'edits/label-add': 'picker_test', 'edits/label-remove-last': 'picker_test',
  'edits/blocker-add-by-id': 'picker_test', 'edits/blocker-remove-by-id': 'picker_test',
  'edits/waiting-on-add': 'picker_test', 'edits/waiting-on-remove': 'picker_test',
  // inline_test: title, criteria, Log composer.
  'edits/criterion-toggle': 'inline_test', 'edits/criterion-add': 'inline_test', 'edits/log-lead-bare': 'inline_test',
  'moves/rename-rewrites-links': 'inline_test',
  // create_test, move_test (also: board drag gives status-change).
  'creates/create-in-triage': 'create_test', 'creates/create-minimal-uses-template-defaults': 'create_test',
  'creates/create-in-no-pod': 'create_test',
  'moves/move-to-other-project': 'move_test',
  'moves/move-to-triage': 'move_test',
  'moves/move-from-triage': 'move_test',
  // To another pod (the issue gets that pod's next ID), and out of every pod.
  'moves/move-to-other-pod': 'move_test',
  'moves/move-to-other-pod-own-issues': 'move_test',
  'moves/move-to-no-pod': 'move_test',
  // bulk_test: the UI's bulk edits are one change to many issues; each file equals that change made alone, one undo.
  // (The golden itself mixes three different changes, which no single UI action makes.)
  'edits/bulk-edit-one-step': 'bulk_test (per-file equivalence)',
  // actions_test: every fixable lint rule from the Problems view.
  'fixes/blocker-canceled': 'actions_test',
  'fixes/claim-incomplete': 'actions_test',
  'fixes/claim-invalid': 'actions_test',
  'fixes/claim-stale': 'actions_test', 'fixes/h1-mismatch': 'actions_test',
  'fixes/header-line-mismatch': 'actions_test',
  'fixes/header-line-missing': 'actions_test',
  'fixes/link-case': 'actions_test',
  'fixes/link-unresolved-renamed': 'actions_test', 'fixes/triage-milestone': 'actions_test',
  'fixes/updated-stale': 'actions_test', 'fixes/yaml-unquoted-link': 'actions_test',
  'fixes/status-required-missing': 'actions_test',
  'fixes/epic-exit-criteria': 'actions_test',
  'fixes/agent-guide-missing': 'actions_test',
  'fixes/agent-guide-outdated': 'actions_test',
  // This file.
  'edits/status-leaving-in-progress-releases-claim': 'acceptance_test',
  'edits/no-op-writes-nothing': 'acceptance_test (the picker sends nothing)',
  'edits/section-set-description': 'issues_view_test (the Description edited in place)',
  'moves/rename-case-only': 'acceptance_test',
  'moves/rename-sanitized-filename': 'acceptance_test', 'moves/rename-same-filename-no-move': 'acceptance_test',
  'moves/rename-epic-rewrites-children': 'acceptance_test',
  'moves/move-from-no-pod-to-project': 'acceptance_test',
  'moves/move-out-of-project-with-parent': 'move_test (the dialog offers the pod\'s own epics with no project)',
  'moves/move-epic-with-issues-to-other-pod-rejected':
      'acceptance_test (the move dialog offers every pod; the core refuses, and nothing is written)',
};

/// Goldens the app's UI doesn't produce, and why.
const excluded = {
  // Agents' workflow: the app acts as the pod lead (TDP §4.2.2); agents use tickify.
  'edits/claim-free': 'agent workflow (tickify claim)', 'edits/claim-expired-taken-over': 'agent workflow',
  'edits/claim-live-rejected': 'agent workflow',
  'edits/release': 'agent workflow (leaving In Progress releases, covered)',
  'edits/log-agent-session': 'agent actor',
  'edits/log-crlf-file': 'agent actor (the composer runs the same core writer)',
  'edits/status-agent-done-rejected': 'agent rule (AG-4)',
  'edits/status-agent-in-review-open-rejected': 'agent rule (AG-4)',
  'creates/create-by-agent': 'agent actor', 'edits/log-member-named': 'another member as actor; the app is the lead',
  // Refusals the UI can't reach: pickers and dialogs only offer valid values.
  'edits/label-unknown-rejected': 'pickers offer pod labels only',
  'edits/milestone-unknown-rejected': 'picker offers project milestones only',
  'edits/parent-not-epic-rejected': 'picker offers epics only',
  'edits/parent-other-project-rejected':
      'the picker offers the epics of the issue\'s own project only (parentEpics, issue_rules_test)',
  'edits/section-set-scope-emptied':
      'same writer as section-set-description; issue_sections_test (emptied, the section goes)',
  'edits/section-criteria-rejected': 'criteria sections are drawn as criteria, never as prose to edit',
  'edits/section-log-rejected': 'the Log is the Activity composer, never prose to edit',
  'edits/section-heading-rejected': 'the core refuses it; the field shows the refusal like any rejected edit',
  'edits/section-missing-rejected': 'the page only offers sections the issue has',
  'moves/move-project-not-in-pod-rejected': 'a destination in the move dialog is a project with its own pod',
  'moves/move-parent-not-epic-rejected': 'move dialog offers epics only',
  // The dialog sends the edit of move-to-other-pod-own-issues (move_test). What becomes of a status the new pod
  // does not have, and of the claim, is the core's; the dialog says it before the move (moveEffect, issue_rules_test).
  'moves/move-to-other-pod-status-falls-back-releases-claim': 'the core\'s outcome of an edit move_test covers',
  'moves/move-unknown-milestone-rejected': 'move dialog offers target milestones only',
  'moves/rename-empty-rejected': 'an empty title is ignored by the editor',
  'edits/criterion-add-epic-rejected': 'an epic\'s page has no field to add a criterion',
  'creates/create-empty-title-rejected': 'the dialog asks for a title first',
  'creates/create-parent-not-epic-rejected': 'the dialog has no parent field',
  'creates/create-unknown-label-rejected': 'the dialog offers pod labels only',
  'creates/create-unknown-milestone-rejected': 'the dialog offers project milestones only',
  'creates/create-in-no-pod-with-project-rejected': 'choosing a project in the dialog sets its pod too',
  // Fields the create dialog doesn't have (UX-7: title, project, milestone, priority, labels); set them after
  // creating, with the pickers.
  'creates/create-in-project': 'parent, blocked_by and status aren\'t dialog fields',
  'creates/create-epic': 'type isn\'t a dialog field',
  'creates/create-in-no-project-with-parent': 'parent isn\'t a dialog field',
  'creates/create-template-with-schema': 'parent and template fields aren\'t dialog fields',
  'creates/create-in-no-pod-second': 'blocked_by isn\'t a dialog field (the next NOPOD number is the core\'s)',
};

void main() {
  final temps = <String>[];
  tearDown(() {
    for (final t in temps) {
      if (Directory(t).existsSync()) Directory(t).deleteSync(recursive: true);
    }
    temps.clear();
  });
  String temp(String Function() make) => make()..let(temps.add);

  test('every M2 golden is covered by a UI test or excluded with a reason', () {
    final all = {
      for (final kind in ['edits', 'moves', 'creates', 'fixes'])
        for (final d in Directory('$goldens/$kind').listSync().whereType<Directory>())
          '$kind/${d.path.split('/').last}',
    };
    expect({...covered.keys}.intersection({...excluded.keys}), isEmpty);
    expect(all.difference({...covered.keys, ...excluded.keys}), isEmpty, reason: 'new goldens need a decision');
    expect({...covered.keys, ...excluded.keys}.difference(all), isEmpty, reason: 'goldens that no longer exist');
  });

  testWidgets('the remaining rows through the UI: no criteria on an epic, leaving In Progress, renames, a no-op', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ws = temp(copyFixture);
    final rec = Recorder(temp(() => Directory.systemTemp.createTempSync('tks_support_').path));
    await tester.runAsync(() => rec.open(ws));
    final nav = Nav();
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    Future<void> at(String id) async {
      nav.go(IssueTarget(id));
      await tester.pumpAndSettle();
      rec.edits.clear();
    }

    Future<void> submit(Key key, String text) async {
      final f = find.descendant(of: find.byKey(key), matching: find.byType(EditableText));
      await tester.ensureVisible(f);
      await tester.enterText(f, text);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
    }

    Future<void> rename(String id, String title) async {
      await at(id);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyE);
      await tester.pumpAndSettle();
      await submit(ValueKey('title-editor-$id'), title);
    }

    Future<void> status(String id, String to) async {
      await at(id);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        to,
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    final recorded = <String, Edit>{};
    // criterion-add-epic-rejected: an epic's page has nowhere to add a criterion.
    await at('ORB-010');
    expect(find.byKey(const ValueKey('add-criterion')), findsNothing);
    await status('ORB-015', 'In Review');
    recorded['edits/status-leaving-in-progress-releases-claim'] = rec.edits.single;
    await status('ORB-007', 'Todo'); // already Todo
    expect(rec.edits, isEmpty, reason: 'no-op-writes-nothing: choosing the current value sends no edit');
    for (final (golden, id, title) in [
      ('moves/rename-case-only', 'ORB-007', 'LINT'),
      ('moves/rename-sanitized-filename', 'ORB-007', 'Lint: every rule'),
      ('moves/rename-same-filename-no-move', 'ORB-012', 'Body writer/ sections and criteria'),
      ('moves/rename-epic-rewrites-children', 'ORB-014', 'User guides'),
    ]) {
      await rename(id, title);
      recorded[golden] = rec.edits.single;
    }

    await stopRepository(tester, rec);
    await tester.runAsync(() async {
      final base = filesOf(temp(copyFixture));
      for (final MapEntry(key: golden, value: edit) in recorded.entries) {
        final dir = temp(copyFixture);
        final j = jsonDecode(File('$goldens/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;
        final c = WorkspaceRepository(supportDir: temp(() => Directory.systemTemp.createTempSync('tks_support_').path))
          ..clock = Clock.fixed(DateTime.parse(j['now']! as String), offset: const Duration(hours: -5))
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        final r = await c.apply(edit);
        expect(r, isA<Applied>(), reason: golden);
        final expected = {...base};
        for (final m in (r as Applied).plan.changes.whereType<Move>()) {
          expected.remove(m.from);
        }
        expected.addAll(filesOf('$goldens/$golden/after'));
        expect(filesOf(dir), expected, reason: golden);
        await c.stopBackgroundWork();
      }
    });
  });

  testWidgets('moves between pods through the dialog: an issue in no pod into a project; an epic with issues is '
      'refused', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const intoProject = 'moves/move-from-no-pod-to-project';
    const epicRefused = 'moves/move-epic-with-issues-to-other-pod-rejected';
    Map<String, Object?> caseOf(String golden) =>
        jsonDecode(File('$goldens/$golden/edit.json').readAsStringSync()) as Map<String, Object?>;

    /// The fixture with the golden's own `files` added (an issue in no pod: the fixture has none).
    String workspaceOf(String golden) {
      final dir = copyFixture();
      for (final MapEntry(key: path, value: text) in ((caseOf(golden)['files'] as Map?) ?? const {}).entries) {
        File('$dir/$path')
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(text as String);
      }
      return dir;
    }

    final ws = temp(() => workspaceOf(intoProject));
    final rec = Recorder(temp(() => Directory.systemTemp.createTempSync('tks_support_').path));
    await tester.runAsync(() => rec.open(ws));
    expect(rec.workspace!.issue('NOPOD-001')?.podKey, noPodKey);
    final nav = Nav()..go(const IssueTarget('NOPOD-001'));
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Shell(repository: rec, nav: nav, main: mainViews(rec, nav, () => const SizedBox())),
      ),
    );
    await tester.pumpAndSettle();

    Future<void> pick(String chip, String text) async {
      await tester.tap(find.byKey(ValueKey('move-$chip')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.descendant(of: find.byKey(const ValueKey('picker')), matching: find.byType(EditableText)),
        text,
      );
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
    }

    Finder where(String label) =>
        find.descendant(of: find.byKey(const ValueKey('move-where')), matching: find.text(label));
    String effect() => tester
        .widget<Text>(find.descendant(of: find.byKey(const ValueKey('move-effect')), matching: find.byType(Text)).first)
        .data!;

    /// Opens the move dialog for the issue shown, from the palette.
    Future<void> openMove(String id) async {
      nav.go(IssueTarget(id));
      await tester.pumpAndSettle();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('palette-item-move')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move')), findsOneWidget);
    }

    Future<Edit> move() async {
      rec.edits.clear();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(rec.edits, hasLength(1));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape); // the recorder refused it, so the dialog is still open
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('move')), findsNothing);
      return rec.edits.single;
    }

    // NOPOD-001 into a project of Orbit, in a milestone: it becomes one of the pod's issues, with its next ID.
    await openMove('NOPOD-001');
    await pick('where', 'P-ORB-001');
    await pick('milestone', 'M1');
    expect(where('To: P-ORB-001 Engine'), findsOneWidget);
    expect(effect(), startsWith('In Orbit it becomes ORB-021. Links follow, and NOPOD-001 still finds it.'));
    final toProject = await move();

    // ORB-010, an epic with issues, to another pod: the dialog offers it, as for any issue.
    await openMove('ORB-010');
    await pick('where', 'Harbor · No project');
    expect(where('To: Harbor · No project'), findsOneWidget);
    final epic = await move();

    await stopRepository(tester, rec);
    await tester.runAsync(() async {
      Future<(ApplyResult, String)> applyFor(String golden, Edit edit) async {
        final dir = temp(() => workspaceOf(golden));
        final c = WorkspaceRepository(supportDir: temp(() => Directory.systemTemp.createTempSync('tks_support_').path))
          ..clock = Clock.fixed(DateTime.parse(caseOf(golden)['now']! as String), offset: const Duration(hours: -5))
          ..lintDelay = const Duration(hours: 1);
        await c.open(dir);
        final r = await c.apply(edit);
        await c.stopBackgroundWork();
        return (r, dir);
      }

      // The move: the golden's files, the old file gone.
      final (moved, dir) = await applyFor(intoProject, toProject);
      expect(moved, isA<Applied>(), reason: intoProject);
      final expected = {...filesOf(temp(() => workspaceOf(intoProject))), ...filesOf('$goldens/$intoProject/after')};
      for (final m in (moved as Applied).plan.changes.whereType<Move>()) {
        expected.remove(m.from);
      }
      expect(expected.keys, isNot(contains('Issues/NOPOD-001.md')));
      expect(filesOf(dir), expected, reason: intoProject);

      // The refusal: the golden's code, and not a file changed.
      final (refused, kept) = await applyFor(epicRefused, epic);
      expect(
        refused,
        isA<Rejected>().having((r) => r.problem.code, 'code', caseOf(epicRefused)['expect']),
        reason: epicRefused,
      );
      expect(filesOf(kept), filesOf(temp(() => workspaceOf(epicRefused))), reason: epicRefused);
    });
  });
}

extension<T> on T {
  T let(void Function(T) f) {
    f(this);
    return this;
  }
}

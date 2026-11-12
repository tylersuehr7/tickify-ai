import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_app/issues/issue_list_view_model.dart';
import 'package:tickify_app/issues/issue_query.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support.dart';

/// An issue list's model: rows, filters, the keyboard, the peek, what the view remembers.
void main() {
  final opened = Opened();
  tearDown(opened.dispose);

  IssueListViewModel model(WorkspaceRepository repository, Nav nav, {IssueQuery? query, bool filters = true}) =>
      IssueListViewModel(
        repository: repository,
        nav: nav,
        viewKey: 'project:P-ORB-001',
        query: query ?? const IssueQuery(project: 'P-ORB-001'),
        filters: filters,
      );

  test('a list starts without closed issues; rows are computed once per workspace and query', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = model(repository, nav);
    expect(vm.current.hideClosed, isTrue);
    final rows = vm.rows;
    expect(identical(rows, vm.rows), isTrue, reason: 'cached');
    expect(vm.ids, isNot(contains(repository.workspace!.issues.values.firstWhere((i) => i.status == 'Done').id)));
    vm.setQuery(vm.current.copyWith(hideClosed: false));
    expect(identical(rows, vm.rows), isFalse, reason: 'a new query, new rows');
    expect(nav.memory.queries['project:P-ORB-001']!.hideClosed, isFalse, reason: 'remembered for the view');
    // Another model for the same view starts from what was remembered.
    expect(model(repository, nav).current.hideClosed, isFalse);
  });

  test('without filter chips, a remembered state filter is dropped', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    nav.memory.queries['project:P-ORB-001'] = const IssueQuery(project: 'P-ORB-001', ready: true, hideClosed: true);
    expect(model(repository, nav, filters: false).current.ready, isFalse);
    expect(model(repository, nav).current.ready, isTrue);
  });

  test(
    'J/K move the cursor, X marks, Shift+X marks a range, Cmd+A marks all, Esc clears, Space peeks, Enter opens',
    () async {
      final (:repository, :nav, :ws) = await opened.fixture();
      final vm = model(repository, nav);
      final ids = vm.ids;
      KeyEventResult key(LogicalKeyboardKey k, {bool shift = false, bool meta = false}) =>
          vm.onKey(k, shift: shift, meta: meta);
      expect(key(LogicalKeyboardKey.keyJ), KeyEventResult.handled);
      expect(nav.selection.current, ids[0]);
      key(LogicalKeyboardKey.keyJ);
      key(LogicalKeyboardKey.keyJ);
      expect(nav.selection.current, ids[2]);
      key(LogicalKeyboardKey.keyK);
      expect(nav.selection.current, ids[1]);
      key(LogicalKeyboardKey.keyX);
      expect(nav.selection.marked, {ids[1]});
      key(LogicalKeyboardKey.keyJ);
      key(LogicalKeyboardKey.keyJ);
      key(LogicalKeyboardKey.keyX, shift: true);
      expect(nav.selection.marked, {ids[1], ids[2], ids[3]});
      expect(key(LogicalKeyboardKey.escape), KeyEventResult.handled);
      expect(nav.selection.marked, isEmpty);
      key(LogicalKeyboardKey.keyA, meta: true);
      expect(nav.selection.marked, ids.toSet());
      nav.selection.clearMarks();
      expect(vm.peeked, isNull);
      key(LogicalKeyboardKey.space);
      expect(vm.peek, isTrue);
      expect(vm.peeked, ids[3]);
      key(LogicalKeyboardKey.escape);
      expect(vm.peek, isFalse);
      key(LogicalKeyboardKey.enter);
      expect(nav.current, IssueTarget(ids[3]));
      expect(key(LogicalKeyboardKey.keyQ), KeyEventResult.ignored);
    },
  );

  test('a click moves the cursor; with Shift it marks the range from the anchor', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = model(repository, nav);
    final ids = vm.ids;
    vm.click(ids[0], shift: false);
    expect(nav.selection.current, ids[0]);
    expect(nav.selection.marked, isEmpty);
    vm.click(ids[2], shift: true);
    expect(nav.selection.marked, {ids[0], ids[1], ids[2]});
    expect(nav.selection.current, ids[2]);
  });

  test('the hidden footer shows everything, then hides it again; the model follows the workspace', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = model(repository, nav);
    final shown = vm.shown;
    vm.toggleHidden();
    expect(vm.current.hideClosed, isFalse);
    expect(vm.shown, greaterThan(shown));
    vm.toggleHidden();
    expect(vm.shown, shown);
    var notified = 0;
    vm.addListener(() => notified++);
    await repository.apply(const SetProperty('ORB-007', 'status', 'Done'));
    expect(notified, greaterThan(0));
    expect(vm.ids, isNot(contains('ORB-007')));
    vm.dispose();
  });
}

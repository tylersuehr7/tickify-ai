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

  test('an issue the quick add made is selected; when a filter hides it, a notice says so', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = model(repository, nav);
    // No filter on: it is in the list, and nothing more is said than the repository's own notice.
    await repository.apply(const CreateIssue('ORB', 'Shown', project: 'P-ORB-001'));
    final shown = repository.workspace!.issues.values.firstWhere((i) => i.title == 'Shown').id;
    final said = repository.notice.value;
    vm.created(shown);
    expect(nav.selection.current, shown);
    expect(vm.ids, contains(shown));
    expect(repository.notice.value, same(said));
    // A project's new issue starts in Backlog: under the Triage filter the list does not show it.
    vm.setQuery(vm.current.copyWith(triage: true));
    await repository.apply(const CreateIssue('ORB', 'Hidden', project: 'P-ORB-001'));
    final hidden = repository.workspace!.issues.values.firstWhere((i) => i.title == 'Hidden').id;
    vm.created(hidden);
    expect(nav.selection.current, hidden);
    expect(vm.ids, isNot(contains(hidden)));
    expect(repository.notice.value!.text, 'Created $hidden. The filters here hide it.');
    expect(repository.notice.value!.error, isFalse);
    vm.dispose();
  });

  test(
    'folding a group changes what shows, not the rows: an issue in a folded group is not "hidden by filters"',
    () async {
      final (:repository, :nav, :ws) = await opened.fixture();
      final vm = model(repository, nav);
      final group = vm.rows.whereType<GroupRow>().first;
      final before = vm.rows.length, shown = vm.shown, ids = vm.ids;
      vm.toggleGroup(group.key);
      expect(vm.isCollapsed(group.key), isTrue);
      expect(vm.rows.length, before - group.count);
      expect(vm.shown, shown, reason: 'the count is of the list, folded groups included');
      final inside = ids.firstWhere((id) => !vm.ids.contains(id));
      final said = repository.notice.value;
      vm.created(inside);
      expect(repository.notice.value, same(said));
      vm.toggleGroup(group.key);
      expect(vm.rows.length, before);
      vm.dispose();
    },
  );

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

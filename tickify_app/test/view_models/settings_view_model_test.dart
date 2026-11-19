import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/common/lists.dart';
import 'package:tickify_app/settings/settings_view_model.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support.dart';

/// Settings' Workflow section, as its model drives it: pick a pod, edit its lists and templates.
void main() {
  final opened = Opened();
  tearDown(opened.dispose);

  /// Applied; a refusal fails with its reason.
  Matcher applied() =>
      isA<ApplyResult>().having((r) => r is Rejected ? '${r.problem}' : 'applied', 'result', 'applied');
  Matcher refused(String code) => isA<Rejected>().having((r) => r.problem.code, 'code', code);

  test('the pods by name; the first is edited until another is picked', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = SettingsViewModel(repository: repository, nav: nav);
    expect(vm.pods.map((t) => t.name), ['Harbor', 'Orbit']);
    expect(vm.pod!.key, 'HAR');
    var notified = 0;
    vm.addListener(() => notified++);
    vm.selectPod('ORB');
    expect(vm.pod!.key, 'ORB');
    expect(notified, 1);
  });

  test('statuses: add before the closing ones, move, rename follows on issues, remove refused in use', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = SettingsViewModel(repository: repository, nav: nav)..selectPod('ORB');
    List<String> statuses() => repository.workspace!.pods['ORB']!.statuses;
    expect(await vm.addStatus(StatusKind.issue, 'QA'), applied());
    expect(statuses().indexOf('QA'), statuses().indexOf('Done') - 1);
    final before = statuses().indexOf('QA');
    expect(await vm.moveStatus(StatusKind.issue, 'QA', -1), applied());
    expect(statuses().indexOf('QA'), before - 1);
    expect(await repository.apply(const SetProperty('ORB-007', 'status', 'QA')), applied());
    expect(await vm.renameStatus(StatusKind.issue, 'QA', 'Checks'), applied());
    expect(statuses(), contains('Checks'));
    expect(repository.workspace!.issue('ORB-007')!.status, 'Checks', reason: 'the issue follows the rename');
    expect(await vm.removeStatus(StatusKind.issue, 'Checks'), refused('status-in-use'));
    expect(await vm.renameStatus(StatusKind.issue, 'Todo', 'Ready'), refused('status-builtin'));
    expect(await repository.apply(const SetProperty('ORB-007', 'status', 'Todo')), applied());
    expect(await vm.removeStatus(StatusKind.issue, 'Checks'), applied());
    expect(statuses(), isNot(contains('Checks')));
    // Milestone statuses rename on the milestones.
    expect(await vm.renameStatus(StatusKind.milestone, 'In Progress', 'Building'), applied());
    expect(repository.workspace!.project('P-ORB-001')!.milestones['M1']!.status, 'Building');
  });

  test('labels: add, rename on every issue that has it, remove strips it; project labels are apart', () async {
    final (:repository, :nav, :ws) = await opened.fixture();
    final vm = SettingsViewModel(repository: repository, nav: nav)..selectPod('ORB');
    expect(await vm.addLabel('ux', forProjects: false), applied());
    expect(repository.workspace!.pods['ORB']!.labels, contains('ux'));
    expect(await vm.renameLabel('core', 'engine', forProjects: false), applied());
    expect(repository.workspace!.issue('ORB-007')!.labels, contains('engine'));
    expect(await vm.removeLabel('engine', forProjects: false), applied());
    expect(repository.workspace!.issue('ORB-007')!.labels, isNot(contains('engine')));
    expect(await vm.addLabel('platform', forProjects: true), applied());
    expect(repository.workspace!.pods['ORB']!.projectLabels, ['platform']);
    expect(repository.workspace!.pods['ORB']!.labels, isNot(contains('platform')));
  });

  test(
    'templates: customizing makes the workspace\'s copy and opens it; deleting it goes back to the built-in',
    () async {
      final (:repository, :nav, :ws) = await opened.fixture();
      final vm = SettingsViewModel(repository: repository, nav: nav)..selectPod('ORB');
      await vm.customizeTemplate('project', '.templates/Project.md');
      expect(repository.workspace!.notes.containsKey('.templates/Project.md'), isTrue);
      expect(nav.current, const DocTarget('.templates/Project.md'));
      await vm.addDocumentTemplate('Design review');
      expect(nav.current, const DocTarget('.templates/Documents/Design review.md'));
      expect(await vm.renameTemplate('.templates/Documents/Design review.md', 'Review'), applied());
      expect(repository.workspace!.notes.containsKey('.templates/Documents/Review.md'), isTrue);
      expect(await vm.deleteTemplate('.templates/Project.md'), applied());
      expect(repository.workspace!.notes.containsKey('.templates/Project.md'), isFalse);
    },
  );

  test('moving an item', () {
    expect(moveItem(['a', 'b', 'c'], 'b', -1), ['b', 'a', 'c']);
    expect(moveItem(['a', 'b', 'c'], 'b', 1), ['a', 'c', 'b']);
    expect(moveItem(['a', 'b', 'c'], 'a', -1), ['a', 'b', 'c']);
    expect(moveItem(['a', 'b', 'c'], 'c', 1), ['a', 'b', 'c']);
    expect(moveItem(['a', 'b', 'c'], 'x', 1), ['a', 'b', 'c']);
  });
}

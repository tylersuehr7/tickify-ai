import 'package:flutter/foundation.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/lists.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// What Settings' Workflow section does: pick a pod, and edit its status lists, labels and templates. Every change
/// is one edit to the pod's README (or a template file) through the repository, which refuses what the format
/// forbids and says why.
class SettingsViewModel extends ChangeNotifier {
  /// Creates the model.
  SettingsViewModel({required this.repository, required this.nav});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (opening a template to edit).
  final Nav nav;

  String? _podKey;

  /// Whose workflow can be edited: the pods, by name (as in the sidebar), then the workspace itself, for the
  /// issues in no pod (format/v2.md F-10).
  List<Pod> get pods {
    final ws = repository.workspace;
    if (ws == null) return const [];
    return [...ws.pods.values.toList()..sort((a, b) => a.name.compareTo(b.name)), ws.noPod];
  }

  /// The pod being edited: the one picked, else the first (the workspace, in one with no pod).
  Pod? get pod => pods.where((t) => t.key == _podKey).firstOrNull ?? pods.firstOrNull;

  /// Picks the pod to edit.
  void selectPod(String key) {
    _podKey = key;
    notifyListeners();
  }

  Future<ApplyResult> _setList(String key, List<String> values, {Map<String, String> renames = const {}}) =>
      repository.apply(SetPodList(pod!.key, key, values, renames: renames));

  // --- statuses -----------------------------------------------------------------------------------------------

  List<String> _statuses(StatusKind kind) => statusesOf(pod!, kind);

  /// Adds [name] before the closing statuses.
  Future<ApplyResult> addStatus(StatusKind kind, String name) {
    final list = _statuses(kind);
    return _setList(kind.key, [...list]..insert(insertStatusAt(list), name));
  }

  /// Moves [status] up ([delta] -1) or down (+1).
  Future<ApplyResult> moveStatus(StatusKind kind, String status, int delta) =>
      _setList(kind.key, moveItem(_statuses(kind), status, delta));

  /// Renames [from] to [to], on every issue, project or document that has it.
  Future<ApplyResult> renameStatus(StatusKind kind, String from, String to) =>
      _setList(kind.key, [for (final s in _statuses(kind)) s == from ? to : s], renames: {from: to});

  /// Removes [status]; refused (with the count) while something is in it.
  Future<ApplyResult> removeStatus(StatusKind kind, String status) => _setList(kind.key, [
    for (final s in _statuses(kind))
      if (s != status) s,
  ]);

  /// Makes document status [status] final (read-only) or not.
  Future<ApplyResult> setFinal(String status, bool isFinal) => _setList('document_final_statuses', [
    for (final s in pod!.documentFinalStatuses)
      if (s != status) s,
    if (isFinal) status,
  ]);

  // --- labels -------------------------------------------------------------------------------------------------

  String _labelsKey(bool forProjects) => forProjects ? 'project_labels' : 'labels';
  List<String> _labels(bool forProjects) => forProjects ? pod!.projectLabels : pod!.labels;

  /// Adds [label] at the end.
  Future<ApplyResult> addLabel(String label, {required bool forProjects}) =>
      _setList(_labelsKey(forProjects), [..._labels(forProjects), label]);

  /// Renames [from] to [to] on everything that has it.
  Future<ApplyResult> renameLabel(String from, String to, {required bool forProjects}) => _setList(
    _labelsKey(forProjects),
    [for (final l in _labels(forProjects)) l == from ? to : l],
    renames: {from: to},
  );

  /// Removes [label] from the list and from everything that had it.
  Future<ApplyResult> removeLabel(String label, {required bool forProjects}) => _setList(_labelsKey(forProjects), [
    for (final l in _labels(forProjects))
      if (l != label) l,
  ]);

  // --- templates ----------------------------------------------------------------------------------------------

  /// Makes the workspace's own copy of the built-in [kind] template (`project`, `issue`) at [path] and opens it.
  Future<void> customizeTemplate(String kind, String path) => _makeAndOpen(CreateTemplate(kind), path);

  /// Makes a document template called [name] and opens it.
  Future<void> addDocumentTemplate(String name) =>
      _makeAndOpen(CreateTemplate('document', name: name), '$documentTemplatesFolder/${sanitizeTitle(name)}.md');

  /// Renames the template at [path].
  Future<ApplyResult> renameTemplate(String path, String name) => repository.apply(RenameTemplate(path, name));

  /// Deletes the template at [path] (a built-in's copy goes back to the built-in).
  Future<ApplyResult> deleteTemplate(String path) => repository.apply(DeleteTemplate(path));

  Future<void> _makeAndOpen(Edit edit, String path) async {
    if (await repository.apply(edit) is Applied) nav.go(DocTarget(path));
  }
}

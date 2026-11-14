import 'package:flutter/foundation.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/lists.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// What Settings' Workflow section does: pick a team, and edit its status lists, labels and templates. Every change
/// is one edit to the team's README (or a template file) through the repository, which refuses what the format
/// forbids and says why.
class SettingsViewModel extends ChangeNotifier {
  /// Creates the model.
  SettingsViewModel({required this.repository, required this.nav});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (opening a template to edit).
  final Nav nav;

  String? _teamKey;

  /// The teams, by name (as in the sidebar).
  List<Team> get teams => (repository.workspace?.teams.values.toList() ?? [])..sort((a, b) => a.name.compareTo(b.name));

  /// The team being edited: the one picked, else the first.
  Team? get team => teams.where((t) => t.key == _teamKey).firstOrNull ?? teams.firstOrNull;

  /// Picks the team to edit.
  void selectTeam(String key) {
    _teamKey = key;
    notifyListeners();
  }

  Future<ApplyResult> _setList(String key, List<String> values, {Map<String, String> renames = const {}}) =>
      repository.apply(SetTeamList(team!.key, key, values, renames: renames));

  // --- statuses -----------------------------------------------------------------------------------------------

  List<String> _statuses(StatusKind kind) => statusesOf(team!, kind);

  /// Adds [name] before the closing statuses.
  Future<ApplyResult> addStatus(StatusKind kind, String name) {
    final list = _statuses(kind);
    return _setList(kind.key, [...list]..insert(insertStatusAt(list), name));
  }

  /// Moves [status] up ([delta] -1) or down (+1).
  Future<ApplyResult> moveStatus(StatusKind kind, String status, int delta) =>
      _setList(kind.key, moveItem(_statuses(kind), status, delta));

  /// Renames [from] to [to], on every issue, project or milestone that has it.
  Future<ApplyResult> renameStatus(StatusKind kind, String from, String to) =>
      _setList(kind.key, [for (final s in _statuses(kind)) s == from ? to : s], renames: {from: to});

  /// Removes [status]; refused (with the count) while something is in it.
  Future<ApplyResult> removeStatus(StatusKind kind, String status) => _setList(kind.key, [
    for (final s in _statuses(kind))
      if (s != status) s,
  ]);

  /// Makes document status [status] final (read-only) or not.
  Future<ApplyResult> setFinal(String status, bool isFinal) => _setList('document_final_statuses', [
    for (final s in team!.documentFinalStatuses)
      if (s != status) s,
    if (isFinal) status,
  ]);

  // --- labels -------------------------------------------------------------------------------------------------

  String _labelsKey(bool forProjects) => forProjects ? 'project_labels' : 'labels';
  List<String> _labels(bool forProjects) => forProjects ? team!.projectLabels : team!.labels;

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

  /// Makes the team's own copy of the built-in [kind] template (`project`, `issue`) at [path] and opens it.
  Future<void> customizeTemplate(String kind, String path) => _makeAndOpen(CreateTemplate(team!.key, kind), path);

  /// Makes a document template called [name] and opens it.
  Future<void> addDocumentTemplate(String name) => _makeAndOpen(
    CreateTemplate(team!.key, 'document', name: name),
    '${team!.folder}/Templates/Documents/${sanitizeTitle(name)}.md',
  );

  /// Makes a recurring issue called [name]: weekly on Monday, into Triage, until its row's Schedule and Where say
  /// otherwise (Settings stays, so they can be set at once).
  Future<ApplyResult> addRecurring(String name) => repository.apply(CreateTemplate(team!.key, 'recurring', name: name));

  /// Renames the template at [path].
  Future<ApplyResult> renameTemplate(String path, String name) => repository.apply(RenameTemplate(path, name));

  /// Deletes the template at [path] (a built-in's copy goes back to the built-in).
  Future<ApplyResult> deleteTemplate(String path) => repository.apply(DeleteTemplate(path));

  Future<void> _makeAndOpen(Edit edit, String path) async {
    if (await repository.apply(edit) is Applied) nav.go(DocTarget(path));
  }
}

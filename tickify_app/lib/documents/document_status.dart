/// A team document's status (FORMAT.md F-39): the picker that sets it, and the row that shows it above the title.
library;

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/shell_scope.dart';
import 'document_rules.dart';

/// The status picker for the document at [path]: its team's document statuses, the final ones marked. Choosing one
/// runs [apply] (by default, the edit itself; the editor writes what is unsaved first).
PickerSpec documentStatusSpec(
  WorkspaceRepository c,
  String path, {
  Future<ApplyResult> Function(String status)? apply,
}) => PickerSpec(
  title: 'Status · ${p.posix.basenameWithoutExtension(path)}',
  items: () {
    final ws = c.workspace;
    final n = ws?.notes[path];
    final team = n == null ? null : documentTeam(ws!, n);
    if (team == null) return const [];
    final now = documentStatus(team, n!);
    return [
      for (final s in team.documentStatuses)
        PickerItem(
          s,
          s,
          leading: StatusIcon(documentGlyphFor(s)),
          detail: team.documentFinalStatuses.contains(s) ? 'Final: read-only' : null,
          checked: s == now,
        ),
    ];
  },
  choose: (it) => (apply ?? (s) => c.apply(SetDocumentStatus(path, s)))(it.id),
);

/// Above a team document's title: its status (click to change it) and, when final, that it is read-only. Nothing for
/// other notes.
class DocumentFacts extends StatelessWidget {
  /// Creates the row.
  const DocumentFacts({super.key, required this.repository, required this.path, required this.setStatus});

  /// The workspace.
  final WorkspaceRepository repository;

  /// The note's path.
  final String path;

  /// Sets the status.
  final Future<ApplyResult> Function(String status) setStatus;

  @override
  Widget build(BuildContext context) {
    final ws = repository.workspace;
    final n = ws?.notes[path];
    final team = n == null ? null : documentTeam(ws!, n);
    if (team == null) return const SizedBox.shrink();
    final t = TickifyTheme.of(context);
    final status = documentStatus(team, n!);
    final known = team.documentStatuses.contains(status);
    final isFinal = team.documentFinalStatuses.contains(status);
    final commands = ShellCommands.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: ThemeTokens.s2),
      child: Wrap(
        spacing: ThemeTokens.s3,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          ValueButton(
            key: const ValueKey('document-status'),
            label: status,
            leading: StatusIcon(documentGlyphFor(status)),
            onTap: ws!.info.writable
                ? () => commands?.pick(documentStatusSpec(repository, path, apply: setStatus))
                : null,
          ),
          if (isFinal)
            Text(
              'Final, so it is read-only. Set another status to edit it.',
              key: const ValueKey('document-final'),
              style: t.small.copyWith(color: t.textFaint),
            )
          else if (!known)
            Text(
              'Not one of ${team.name}\'s document statuses',
              key: const ValueKey('document-status-unknown'),
              style: t.small.copyWith(color: t.warning),
            ),
        ],
      ),
    );
  }
}

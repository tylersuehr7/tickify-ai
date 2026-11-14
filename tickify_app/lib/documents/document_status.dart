/// A team document's status and version (FORMAT.md F-39, F-40): the pickers that set them, and what shows above its
/// title.
library;

import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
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

/// The New version picker for the document at [path] (F-40): a minor or a major revision, each with the version it
/// makes. Choosing one runs [apply].
PickerSpec documentVersionSpec(
  WorkspaceRepository c,
  String path, {
  required Future<ApplyResult> Function({required bool major}) apply,
}) => PickerSpec(
  title: 'New version · ${p.posix.basenameWithoutExtension(path)}',
  items: () {
    final n = c.workspace?.notes[path];
    if (n == null) return const [];
    final v = documentVersion(n);
    return [
      PickerItem('minor', 'Minor revision', detail: '$v → ${nextDocumentVersion(v, major: false) ?? '?'}'),
      PickerItem('major', 'Major revision', detail: '$v → ${nextDocumentVersion(v, major: true) ?? '?'}'),
    ];
  },
  choose: (it) => apply(major: it.id == 'major'),
);

/// Above a team document's title: when a newer version supersedes it, a banner that says so and leads there; then
/// its status (click to change it), its version, the version it supersedes (with Compare), and New version once it
/// is final. Nothing for other notes.
class DocumentFacts extends StatelessWidget {
  /// Creates the row.
  const DocumentFacts({
    super.key,
    required this.repository,
    required this.nav,
    required this.path,
    required this.setStatus,
    required this.newVersion,
  });

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (to the other versions).
  final Nav nav;

  /// The note's path.
  final String path;

  /// Sets the status.
  final Future<ApplyResult> Function(String status) setStatus;

  /// Makes a new version.
  final Future<ApplyResult> Function({required bool major}) newVersion;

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
    final writable = ws!.info.writable;
    final commands = ShellCommands.of(context);
    final version = documentVersion(n);
    final newer = supersededDocuments(ws)[path];
    final older = supersededPath(ws, n);
    final olderVersion = older == null ? null : documentVersion(ws.notes[older]!);
    String name(String path) => p.posix.basenameWithoutExtension(path);
    TextStyle small(Color c) => t.small.copyWith(color: c);
    return Padding(
      padding: const EdgeInsets.only(bottom: ThemeTokens.s2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (newer != null)
            Container(
              key: const ValueKey('document-superseded'),
              margin: const EdgeInsets.only(bottom: ThemeTokens.s3),
              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s3),
              decoration: BoxDecoration(
                color: t.warning.withValues(alpha: .08),
                border: Border.all(color: t.warning.withValues(alpha: .3)),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Superseded by version ${documentVersion(newer)}. This one is kept as it was decided.',
                      style: small(t.text),
                    ),
                  ),
                  const SizedBox(width: ThemeTokens.s3),
                  TButton(
                    'Compare',
                    key: const ValueKey('document-compare-newer'),
                    onPressed: commands?.compare == null ? null : () => commands!.compare!(path, newer.path),
                  ),
                  const SizedBox(width: ThemeTokens.s2),
                  TButton(
                    'Open ${documentVersion(newer)}',
                    key: const ValueKey('document-open-newer'),
                    kind: ButtonKind.primary,
                    onPressed: () => nav.go(DocTarget(newer.path)),
                  ),
                ],
              ),
            ),
          Wrap(
            spacing: ThemeTokens.s3,
            runSpacing: ThemeTokens.s2,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ValueButton(
                key: const ValueKey('document-status'),
                label: status,
                leading: StatusIcon(documentGlyphFor(status)),
                // A superseded version's status stays as it was decided.
                onTap: writable && newer == null
                    ? () => commands?.pick(documentStatusSpec(repository, path, apply: setStatus))
                    : null,
              ),
              Text('Version $version', key: const ValueKey('document-version'), style: small(t.textDim)),
              if (older != null) ...[
                GestureDetector(
                  key: const ValueKey('document-supersedes'),
                  onTap: () => nav.go(DocTarget(older)),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Text('Supersedes ${name(older)}', style: small(t.accent)),
                  ),
                ),
                ValueButton(
                  key: const ValueKey('document-compare'),
                  label: 'Compare with $olderVersion',
                  faint: true,
                  onTap: commands?.compare == null ? null : () => commands!.compare!(older, path),
                ),
              ],
              if (writable && canSupersede(ws, path))
                ValueButton(
                  key: const ValueKey('document-new-version'),
                  label: 'New version…',
                  faint: true,
                  onTap: () => commands?.pick(documentVersionSpec(repository, path, apply: newVersion)),
                ),
              if (isFinal && newer == null)
                Text(
                  'Final & read-only. Make new version or change status to edit again.',
                  key: const ValueKey('document-final'),
                  style: small(t.textFaint),
                )
              else if (!known)
                Text(
                  'Not one of ${team.name}\'s document statuses',
                  key: const ValueKey('document-status-unknown'),
                  style: small(t.warning),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

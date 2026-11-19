import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/text_diff.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/note_history.dart';
import '../data/workspace_repository.dart';
import 'link_preview.dart';

/// When a version was replaced, for the list: `Today 14:02`, `Yesterday 09:15`, `Nov 3 09:15`.
String versionTime(DateTime at, DateTime now) {
  final hm = '${at.hour.toString().padLeft(2, '0')}:${at.minute.toString().padLeft(2, '0')}';
  return '${relativeDate(at, now)} $hm';
}

/// The earlier versions of the note at [path]: pick one to see what has changed since, and restore it (one edit,
/// which ⌘Z takes back).
class HistoryDialog extends StatefulWidget {
  /// Creates the dialog.
  const HistoryDialog({super.key, required this.repository, required this.path, required this.onClose});

  /// The workspace.
  final WorkspaceRepository repository;

  /// The note.
  final String path;

  /// Closes it.
  final VoidCallback onClose;

  @override
  State<HistoryDialog> createState() => _HistoryDialogState();
}

class _HistoryDialogState extends State<HistoryDialog> {
  late final List<NoteVersion> _versions = widget.repository.noteHistory?.versions(widget.path) ?? const [];
  var _selected = 0;
  var _busy = false;
  String? _error;

  String _body(String text) => noteBodyText(parseNote(widget.path, text));

  Future<void> _restore() async {
    if (_versions.isEmpty || _busy) return;
    setState(() => _busy = true);
    final r = await widget.repository.restoreVersion(widget.path, _versions[_selected].text);
    if (!mounted) return;
    if (r is Applied) {
      widget.onClose();
    } else {
      setState(() {
        _busy = false;
        _error = r is Rejected ? r.problem.message : 'The note changed meanwhile; try again';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = widget.repository.workspace;
    final current = ws?.notes[widget.path];
    final title = ws == null ? widget.path : describeNote(ws, widget.path).title;
    // A final document (F-34) is read-only: its history can be read, not restored.
    final writable = ws != null && ws.info.writable && !isFinalDocument(ws, widget.path);
    final now = widget.repository.clock.now();
    return DialogFrame(
      key: const ValueKey('history'),
      title: 'History · $title',
      width: 960,
      onClose: widget.onClose,
      onSubmit: writable ? _restore : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 500,
            child: _versions.isEmpty || current == null
                ? Center(
                    child: Text(
                      'No earlier versions yet. One is kept each time the note changes, here or anywhere else.',
                      style: t.dim,
                    ),
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 250,
                        child: ListView(
                          children: [
                            for (final (k, v) in _versions.indexed)
                              _VersionRow(
                                key: ValueKey('version-$k'),
                                time: versionTime(v.at, now),
                                note: v.mine ? 'Before your edits' : 'Before a change from outside the app',
                                selected: k == _selected,
                                onTap: () => setState(() => _selected = k),
                              ),
                          ],
                        ),
                      ),
                      Container(
                        width: 1,
                        margin: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
                        color: t.border,
                      ),
                      Expanded(
                        child: DiffView(
                          key: ValueKey('diff-$_selected'),
                          lines: diffLines(_body(_versions[_selected].text), _body(current.text)),
                          summary: (added, removed) => added == 0 && removed == 0
                              ? 'The same as now.'
                              : 'Changes since this version: +$added −$removed lines',
                        ),
                      ),
                    ],
                  ),
          ),
          if (writable && _versions.isNotEmpty)
            DialogFooter(
              error: _error,
              label: 'Restore this version',
              busy: _busy,
              onClose: widget.onClose,
              onSubmit: _restore,
            ),
        ],
      ),
    );
  }
}

class _VersionRow extends StatelessWidget {
  const _VersionRow({super.key, required this.time, required this.note, required this.selected, required this.onTap});
  final String time, note;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2 + 2),
          decoration: BoxDecoration(
            color: selected ? t.selected : null,
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(time, style: t.body.copyWith(fontWeight: FontWeight.w500)),
              const SizedBox(height: 2),
              Text(note, style: t.small.copyWith(color: t.textFaint)),
            ],
          ),
        ),
      ),
    );
  }
}

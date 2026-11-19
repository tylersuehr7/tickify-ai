/// A document's status and version (format/v1.md F-39, F-40): the pickers that set them, and what shows above its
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

/// The status picker for the document at [path]: its workflow's statuses (its team's, or the workspace's), the final
/// ones marked. Choosing one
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
    final workflow = n == null ? null : documentWorkflow(ws!, n);
    if (workflow == null) return const [];
    final now = documentStatus(workflow, n!);
    return [
      for (final s in workflow.statuses)
        PickerItem(
          s,
          s,
          leading: StatusIcon(documentGlyphFor(s)),
          detail: workflow.finalStatuses.contains(s) ? 'Final: read-only' : null,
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

/// Above a document's title: when a newer version supersedes it, a banner that says so and leads there; then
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
    final workflow = n == null ? null : documentWorkflow(ws!, n);
    if (workflow == null) return const SizedBox.shrink();
    final t = TickifyTheme.of(context);
    final status = documentStatus(workflow, n!);
    final known = workflow.statuses.contains(status);
    final isFinal = workflow.finalStatuses.contains(status);
    final writable = ws!.info.writable;
    final commands = ShellCommands.of(context);
    final version = documentVersion(n);
    final newer = supersededDocuments(ws)[path];
    final older = supersededPath(ws, n);
    final olderVersion = older == null ? null : documentVersion(ws.notes[older]!);
    TextStyle small(Color c) => t.small.copyWith(color: c, fontFeatures: const [FontFeature.tabularFigures()]);
    const dot = _Dot();
    final pickStatus =
        writable &&
            newer ==
                null // a superseded version's status stays as it was decided
        ? () => commands?.pick(documentStatusSpec(repository, path, apply: setStatus))
        : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (newer != null)
            Container(
              key: const ValueKey('document-superseded'),
              margin: const EdgeInsets.only(bottom: ThemeTokens.s3),
              padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, 6, ThemeTokens.s3, 6),
              decoration: BoxDecoration(
                color: t.warning.withValues(alpha: .07),
                border: Border.all(color: t.warning.withValues(alpha: .22)),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
              ),
              child: Row(
                children: [
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: t.warning, shape: BoxShape.circle),
                  ),
                  const SizedBox(width: ThemeTokens.s2),
                  Expanded(
                    child: Text.rich(
                      TextSpan(
                        children: [
                          const TextSpan(text: 'Superseded by '),
                          TextSpan(
                            text: 'v${documentVersion(newer)}',
                            style: TextStyle(color: t.text, fontWeight: FontWeight.w600),
                          ),
                          const TextSpan(text: ' · kept as it was decided'),
                        ],
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small(t.textDim),
                    ),
                  ),
                  const SizedBox(width: ThemeTokens.s3),
                  _Link(
                    'Compare',
                    key: const ValueKey('document-compare-newer'),
                    onTap: commands?.compare == null ? null : () => commands!.compare!(path, newer.path),
                  ),
                  dot,
                  _Link(
                    'Open v${documentVersion(newer)} →',
                    key: const ValueKey('document-open-newer'),
                    strong: true,
                    onTap: () => nav.go(DocTarget(newer.path)),
                  ),
                ],
              ),
            ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Wrap(
                  spacing: ThemeTokens.s2,
                  runSpacing: ThemeTokens.s1,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _StatusPill(key: const ValueKey('document-status'), status: status, onTap: pickStatus),
                    const _Rule(),
                    Text('v$version', key: const ValueKey('document-version'), style: small(t.textDim)),
                    if (older != null) ...[
                      dot,
                      _Link(
                        'Supersedes v$olderVersion',
                        key: const ValueKey('document-supersedes'),
                        onTap: () => nav.go(DocTarget(older)),
                      ),
                      _Link(
                        'Compare',
                        key: const ValueKey('document-compare'),
                        faint: true,
                        onTap: commands?.compare == null ? null : () => commands!.compare!(older, path),
                      ),
                    ],
                    if (isFinal && newer == null) ...[
                      const _Rule(),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _LockGlyph(color: t.textFaint),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              'Final & read-only. Make new version or change status to edit again.',
                              key: const ValueKey('document-final'),
                              style: small(t.textFaint),
                            ),
                          ),
                        ],
                      ),
                    ] else if (!known) ...[
                      const _Rule(),
                      Text(
                        'Not one of ${workflow.team == null ? 'the workspace' : workflow.team!.name}\'s document statuses',
                        key: const ValueKey('document-status-unknown'),
                        style: small(t.warning),
                      ),
                    ],
                  ],
                ),
              ),
              if (writable && canSupersede(ws, path)) ...[
                const SizedBox(width: ThemeTokens.s3),
                _GhostButton(
                  key: const ValueKey('document-new-version'),
                  label: 'New version',
                  onTap: () => commands?.pick(documentVersionSpec(repository, path, apply: newVersion)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// A document's status above its title: a pill tinted its status's color; under the pointer, a chevron says it
/// changes. Without [onTap], plain.
class _StatusPill extends StatefulWidget {
  const _StatusPill({super.key, required this.status, required this.onTap});
  final String status;
  final VoidCallback? onTap;

  @override
  State<_StatusPill> createState() => _StatusPillState();
}

class _StatusPillState extends State<_StatusPill> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final glyph = documentGlyphFor(widget.status);
    final tint = statusColor(t, glyph);
    final on = widget.onTap != null && _hover;
    return MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: widget.onTap != null,
          label: 'Status: ${widget.status}',
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 22,
            padding: EdgeInsets.only(left: 7, right: widget.onTap == null ? 9 : 6),
            decoration: BoxDecoration(
              color: tint.withValues(alpha: on ? .18 : .10),
              border: Border.all(color: tint.withValues(alpha: on ? .45 : .24)),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatusIcon(glyph, size: 12),
                const SizedBox(width: 5),
                Text(
                  widget.status,
                  style: t.small.copyWith(color: t.text, fontWeight: FontWeight.w500),
                ),
                if (widget.onTap != null) ...[
                  const SizedBox(width: 4),
                  AnimatedOpacity(
                    duration: ThemeTokens.quick,
                    opacity: on ? 1 : .55,
                    child: TChevronDown(color: t.textDim, size: 8),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A small text link: dim (or [faint]), the accent under the pointer; [strong] is the accent already.
class _Link extends StatefulWidget {
  const _Link(this.label, {super.key, required this.onTap, this.faint = false, this.strong = false});
  final String label;
  final VoidCallback? onTap;
  final bool faint, strong;

  @override
  State<_Link> createState() => _LinkState();
}

class _LinkState extends State<_Link> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final rest = widget.strong ? t.accent : (widget.faint ? t.textFaint : t.textDim);
    return MouseRegion(
      cursor: widget.onTap == null ? MouseCursor.defer : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Text(
          widget.label,
          style: t.small.copyWith(
            color: widget.onTap != null && _hover ? t.accent : rest,
            fontWeight: widget.strong ? FontWeight.w600 : null,
            decoration: widget.onTap != null && _hover ? TextDecoration.underline : null,
            decorationColor: t.accent.withValues(alpha: .5),
          ),
        ),
      ),
    );
  }
}

/// A quiet button at the end of the line: a hairline outline and a +, filled in under the pointer.
class _GhostButton extends StatefulWidget {
  const _GhostButton({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_GhostButton> createState() => _GhostButtonState();
}

class _GhostButtonState extends State<_GhostButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          label: widget.label,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 22,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: BoxDecoration(
              color: _hover ? t.hover : const Color(0x00000000),
              border: Border.all(color: _hover ? t.textFaint.withValues(alpha: .5) : t.border),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('+', style: t.small.copyWith(color: _hover ? t.accent : t.textDim, fontSize: 12, height: 1)),
                const SizedBox(width: 4),
                Text(widget.label, style: t.small.copyWith(color: _hover ? t.text : t.textDim)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A short vertical hairline between groups.
class _Rule extends StatelessWidget {
  const _Rule();

  @override
  Widget build(BuildContext context) => Container(width: 1, height: 12, color: TickifyTheme.of(context).border);
}

/// A middle dot between items of one group.
class _Dot extends StatelessWidget {
  const _Dot();

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 2),
      child: Text('·', style: t.small.copyWith(color: t.textFaint)),
    );
  }
}

/// A small padlock: final, so read-only.
class _LockGlyph extends StatelessWidget {
  const _LockGlyph({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) =>
      SizedBox(width: 10, height: 11, child: CustomPaint(painter: _LockPainter(color)));
}

class _LockPainter extends CustomPainter {
  _LockPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(.6, h * .45, w - 1.2, h * .55 - .6), const Radius.circular(1.6)),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .25, h * .45)
        ..lineTo(w * .25, h * .3)
        ..arcToPoint(Offset(w * .75, h * .3), radius: Radius.circular(w * .25))
        ..lineTo(w * .75, h * .45),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_LockPainter old) => old.color != color;
}

/// A document's status as a button in a list's Status column: its icon and name, a soft wash under the pointer,
/// [onTap] picks another. Without [onTap] (read-only, superseded) it is plain.
class DocumentStatusButton extends StatefulWidget {
  /// Creates the button.
  const DocumentStatusButton({super.key, required this.status, required this.onTap, this.isFinal = false});

  /// The status shown.
  final String status;

  /// Picks another; null: not changeable here.
  final VoidCallback? onTap;

  /// Whether [status] is final (the document is read-only), for screen readers.
  final bool isFinal;

  @override
  State<DocumentStatusButton> createState() => _DocumentStatusButtonState();
}

class _DocumentStatusButtonState extends State<DocumentStatusButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          label: 'Status: ${widget.status}${widget.isFinal ? ', final, so read-only' : ''}',
          button: enabled,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2, vertical: 3),
            decoration: BoxDecoration(
              color: enabled && _hover ? t.hover : const Color(0x00000000),
              border: Border.all(color: enabled && _hover ? t.border : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                StatusIcon(documentGlyphFor(widget.status)),
                const SizedBox(width: ThemeTokens.s2),
                Flexible(
                  child: Text(
                    widget.status,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(color: enabled && _hover ? t.text : t.textDim),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

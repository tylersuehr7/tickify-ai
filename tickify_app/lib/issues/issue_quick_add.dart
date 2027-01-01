import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'issue_rules.dart';

/// The top row of an issue list: type a title, press Enter, and it is an issue of the list's place, with nothing
/// else to decide. In the workspace's Issues that is an issue in no pod; in a pod's, one of the pod's own; both
/// start in Triage (format/v2.md F-10). In a project's (or a milestone's) it is an issue of the project, in Backlog.
/// Focus stays in the row for the next one; Esc gives the keyboard back.
class IssueQuickAdd extends StatefulWidget {
  /// Creates the row for [pod] ([noPodKey]: no pod), and for [project] and [milestone] when given.
  const IssueQuickAdd({
    super.key,
    required this.repository,
    required this.nav,
    required this.pod,
    this.project,
    this.milestone,
  });

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (the new issue is selected).
  final Nav nav;

  /// Pod key; [noPodKey] for an issue in no pod.
  final String pod;

  /// The project's ID, for an issue of a project.
  final String? project;

  /// `M<n>`, for an issue of a milestone of [project].
  final String? milestone;

  @override
  State<IssueQuickAdd> createState() => _IssueQuickAddState();
}

class _IssueQuickAddState extends State<IssueQuickAdd> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'issue-quick-add');
  var _busy = false;

  void _rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    _focus.addListener(_rebuild);
    _text.addListener(_rebuild);
  }

  @override
  void dispose() {
    _focus.removeListener(_rebuild);
    _text.removeListener(_rebuild);
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    _focus.requestFocus(); // a single-line field lets go of focus on Enter; keep it for the next issue
    final title = _text.text.trim();
    if (title.isEmpty || _busy) return;
    setState(() => _busy = true);
    final r = await widget.repository.apply(
      CreateIssue(
        widget.pod,
        title,
        project: widget.project,
        fields: {if (widget.milestone != null) 'milestone': widget.milestone},
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    if (r case Applied(:final plan)) {
      _text.clear();
      final created = plan.changes.whereType<Create>().firstOrNull;
      if (created != null) widget.nav.selection.select(created.path.split('/').last.replaceFirst('.md', ''));
    }
    // A refusal keeps the text; the repository's notice says why.
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = widget.repository.workspace;
    if (ws == null || !ws.info.writable) return const SizedBox.shrink();
    final focused = _focus.hasFocus;
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _focus.requestFocus,
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: AnimatedContainer(
          key: const ValueKey('issue-quick-add'),
          duration: ThemeTokens.quick,
          height: 42,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6),
          decoration: BoxDecoration(
            color: focused ? t.hover : const Color(0x00000000),
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              SizedBox.square(dimension: 14, child: CustomPaint(painter: _Plus(focused ? t.accent : t.textFaint))),
              const SizedBox(width: ThemeTokens.s4),
              Expanded(
                child: Stack(
                  alignment: Alignment.centerLeft,
                  children: [
                    if (_text.text.isEmpty)
                      IgnorePointer(
                        child: Text(
                          quickAddPlaceholder(ws, widget.pod, project: widget.project, milestone: widget.milestone),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.body.copyWith(color: t.textFaint),
                        ),
                      ),
                    TEditable(controller: _text, focusNode: _focus, style: t.body, onSubmitted: (_) => _add()),
                  ],
                ),
              ),
              if (_text.text.trim().isNotEmpty) ...[
                const SizedBox(width: ThemeTokens.s3),
                Text(_busy ? 'Adding…' : 'to add', style: t.small.copyWith(color: t.textFaint)),
                const SizedBox(width: ThemeTokens.s2),
                const TKbd('↵'),
              ],
            ],
          ),
        ),
      ),
    );
    return row;
  }
}

class _Plus extends CustomPainter {
  _Plus(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final w = size.width, c = w / 2;
    canvas.drawLine(Offset(c, 2), Offset(c, w - 2), p);
    canvas.drawLine(Offset(2, c), Offset(w - 2, c), p);
  }

  @override
  bool shouldRepaint(_Plus old) => old.color != color;
}

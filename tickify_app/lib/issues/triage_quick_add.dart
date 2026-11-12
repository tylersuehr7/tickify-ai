import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// The top row of a team's Triage: type a title, press Enter, and it is a Triage issue of [team] (no project, no
/// milestone, the template's defaults). Focus stays in the row for the next one; Esc gives the keyboard back.
class TriageQuickAdd extends StatefulWidget {
  /// Creates the row for [team].
  const TriageQuickAdd({super.key, required this.repository, required this.nav, required this.team});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (the new issue is selected).
  final Nav nav;

  /// Team key.
  final String team;

  @override
  State<TriageQuickAdd> createState() => _TriageQuickAddState();
}

class _TriageQuickAddState extends State<TriageQuickAdd> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'triage-quick-add');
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
    final r = await widget.repository.apply(CreateIssue(widget.team, title));
    if (!mounted) return;
    setState(() => _busy = false);
    if (r case Applied(:final plan)) {
      _text.clear();
      final created = plan.changes.whereType<Create>().firstOrNull;
      if (created != null) widget.nav.selection.select(created.path.split('/').last.split(' ').first);
    }
    // A refusal keeps the text; the repository's notice says why.
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = widget.repository.workspace;
    if (ws == null || !ws.info.writable) return const SizedBox.shrink();
    final focused = _focus.hasFocus;
    final team = ws.team(widget.team);
    final row = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _focus.requestFocus,
      child: MouseRegion(
        cursor: SystemMouseCursors.text,
        child: AnimatedContainer(
          key: const ValueKey('triage-quick-add'),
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
                          'New issue in ${ws.team(widget.team)?.name ?? widget.team} Triage',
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
    if (team == null || team.statuses.contains('Triage')) return row;
    // A team from before the Triage status: offer it once, here, rather than change its README behind its back.
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          key: const ValueKey('triage-status-offer'),
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: t.warning.withValues(alpha: .07),
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              const StatusIcon('Triage'),
              const SizedBox(width: ThemeTokens.s4),
              Expanded(
                child: Text(
                  '${team.name} has no Triage status. With one, new issues here start in Triage until you accept '
                  'them into a project.',
                  style: t.dim,
                ),
              ),
              const SizedBox(width: ThemeTokens.s4),
              TButton(
                'Add Triage status',
                key: const ValueKey('add-triage-status'),
                onPressed: () =>
                    widget.repository.apply(SetTeamList(team.key, 'statuses', ['Triage', ...team.statuses])),
              ),
            ],
          ),
        ),
        row,
      ],
    );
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

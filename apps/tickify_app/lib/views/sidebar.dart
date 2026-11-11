import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/nav.dart';
import 'page_header.dart' show ChevronPainter;

/// One sidebar row.
class SidebarEntry {
  /// Creates an entry.
  const SidebarEntry(this.label, this.target, {this.depth = 0, this.count, this.header = false, this.team});

  /// The text.
  final String label;

  /// Where it goes (null for headers that only group).
  final NavTarget? target;

  /// Indent level.
  final int depth;

  /// A count shown on the right.
  final int? count;

  /// Whether it is a group header.
  final bool header;

  /// The team it belongs to.
  final String? team;
}

/// The sidebar's rows for [ws] (PRD UX-1): the workspace, then each team with its Triage, Projects and Resources.
/// Projects and milestones are not rows: they are reached from Projects (and the palette).
List<SidebarEntry> sidebarEntries(Workspace ws, {int? problems}) {
  final out = <SidebarEntry>[
    SidebarEntry(ws.info.title ?? 'Workspace', const WorkspaceTarget(), header: true),
    SidebarEntry('Problems', const ProblemsTarget(), depth: 1, count: problems),
  ];
  for (final t in ws.teams.values.toList()..sort((a, b) => a.name.compareTo(b.name))) {
    out.add(SidebarEntry(t.name, null, header: true, team: t.key));
    final projects = ws.projects.values.where((p) => p.teamKey == t.key).toList()..sort((a, b) => a.id.compareTo(b.id));
    out.add(
      SidebarEntry(
        'Triage',
        TriageTarget(t.key),
        depth: 1,
        count: ws.issues.values.where((i) => i.teamKey == t.key && i.inTriage).length,
        team: t.key,
      ),
    );
    out.add(SidebarEntry('Projects', TeamProjectsTarget(t.key), depth: 1, count: projects.length, team: t.key));
    out.add(
      SidebarEntry(
        'Resources',
        TeamResourcesTarget(t.key),
        depth: 1,
        count: ws.notes.values
            .where((n) => n.kind == NoteKind.document && n.path.startsWith('${t.folder}/Resources/'))
            .length,
        team: t.key,
      ),
    );
  }
  return out;
}

/// The sidebar: a search pill and a New button on top, the rows (with a keyboard highlight and the current target
/// marked), and "New team" and the shortcuts sheet at the bottom. It has no panel of its own: it sits straight on
/// the window frame, and the content canvas floats beside it.
class Sidebar extends StatelessWidget {
  /// Creates the sidebar.
  const Sidebar({
    super.key,
    required this.entries,
    required this.current,
    required this.highlight,
    required this.onOpen,
    this.onSearch,
    this.canBack = false,
    this.canForward = false,
    this.onBack,
    this.onForward,
    this.onNew,
    this.onNewTeam,
    this.onShortcuts,
    this.onSettings,
  });

  /// The rows.
  final List<SidebarEntry> entries;

  /// The open target.
  final NavTarget current;

  /// The keyboard-highlighted row.
  final int highlight;

  /// Opens a row's target.
  final ValueChanged<int> onOpen;

  /// Opens the search palette.
  final VoidCallback? onSearch;

  /// Whether the back arrow does anything.
  final bool canBack;

  /// Whether the forward arrow does anything.
  final bool canForward;

  /// Goes back.
  final VoidCallback? onBack;

  /// Goes forward.
  final VoidCallback? onForward;

  /// Opens the New menu below [anchor] for [team]: a team's "+" is the only thing that opens it.
  final void Function(Rect anchor, {String? team})? onNew;

  /// Opens the new-team dialog.
  final VoidCallback? onNewTeam;

  /// Opens the shortcuts sheet.
  final VoidCallback? onShortcuts;

  /// Opens Settings.
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The window buttons sit at the left of this strip; back and forward at the right.
          SizedBox(
            height: TickityThemeTokens.titlebar,
            child: Padding(
              padding: const EdgeInsets.only(right: TickityThemeTokens.s3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _ArrowButton(key: const ValueKey('nav-back'), left: true, onTap: canBack ? onBack : null),
                  const SizedBox(width: 2),
                  _ArrowButton(key: const ValueKey('nav-forward'), left: false, onTap: canForward ? onForward : null),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
            child: _Pill(
              key: const ValueKey('sidebar-search'),
              glyph: _Glyph.search,
              label: 'Search or run a command',
              hint: '⌘K',
              onTap: onSearch,
            ),
          ),
          Expanded(
            child: ListView.builder(
              key: const ValueKey('sidebar-list'),
              padding: const EdgeInsets.fromLTRB(
                TickityThemeTokens.s3,
                TickityThemeTokens.s4,
                TickityThemeTokens.s3,
                TickityThemeTokens.s4,
              ),
              itemCount: entries.length,
              itemBuilder: (context, k) {
                final e = entries[k];
                return _SidebarRow(
                  key: ValueKey('sidebar-$k'),
                  entry: e,
                  selected: e.target != null && e.target == current,
                  highlighted: k == highlight,
                  first: k == 0,
                  onTap: e.target == null ? null : () => onOpen(k),
                  onNew: e.header && e.team != null && onNew != null ? (rect) => onNew!(rect, team: e.team) : null,
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TickityThemeTokens.s3,
              TickityThemeTokens.s2,
              TickityThemeTokens.s3,
              TickityThemeTokens.s3,
            ),
            child: Row(
              children: [
                Expanded(
                  child: _Pill(
                    key: const ValueKey('sidebar-new-team'),
                    glyph: _Glyph.plus,
                    label: 'New team',
                    onTap: onNewTeam,
                    quiet: true,
                  ),
                ),
                const SizedBox(width: TickityThemeTokens.s2),
                _GearButton(key: const ValueKey('sidebar-settings'), onTap: onSettings),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const ValueKey('sidebar-shortcuts'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onShortcuts,
                    child: Padding(padding: const EdgeInsets.all(TickityThemeTokens.s2), child: const TKbd('?')),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The cog that opens Settings.
class _GearButton extends StatefulWidget {
  const _GearButton({super.key, required this.onTap});
  final VoidCallback? onTap;

  @override
  State<_GearButton> createState() => _GearButtonState();
}

class _GearButtonState extends State<_GearButton> {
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
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Center(
            child: SizedBox.square(
              dimension: 15,
              child: CustomPaint(painter: _GearPainter(_hover ? t.textDim : t.textFaint)),
            ),
          ),
        ),
      ),
    );
  }
}

class _GearPainter extends CustomPainter {
  _GearPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero), r = size.width / 2;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    for (var k = 0; k < 8; k++) {
      final a = k * math.pi / 4;
      canvas.drawLine(
        c + Offset(math.cos(a), math.sin(a)) * (r * .62),
        c + Offset(math.cos(a), math.sin(a)) * (r - .8),
        stroke,
      );
    }
    canvas.drawCircle(c, r * .58, stroke);
    canvas.drawCircle(c, r * .22, stroke);
  }

  @override
  bool shouldRepaint(_GearPainter old) => old.color != color;
}

enum _Glyph { search, plus }

/// A rounded button-row: a glyph, a label, an optional shortcut hint. [quiet] drops the fill until hovered.
class _Pill extends StatefulWidget {
  const _Pill({super.key, required this.glyph, required this.label, this.hint, this.onTap, this.quiet = false});
  final _Glyph glyph;
  final String label;
  final String? hint;
  final VoidCallback? onTap;
  final bool quiet;

  @override
  State<_Pill> createState() => _PillState();
}

class _PillState extends State<_Pill> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: widget.quiet && !_hover
                ? const Color(0x00000000)
                : (_hover ? t.selected.withValues(alpha: .6) : t.hover),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              SizedBox.square(dimension: 14, child: CustomPaint(painter: _ActionGlyph(widget.glyph, t.textDim))),
              const SizedBox(width: TickityThemeTokens.s3),
              Expanded(
                child: Text(widget.label, maxLines: 1, style: t.body.copyWith(color: t.textDim)),
              ),
              if (widget.hint != null) TKbd(widget.hint!),
            ],
          ),
        ),
      ),
    );
  }
}

/// A back or forward arrow in the strip beside the window buttons; dimmed when there is nowhere to go.
class _ArrowButton extends StatefulWidget {
  const _ArrowButton({super.key, required this.left, required this.onTap});
  final bool left;
  final VoidCallback? onTap;

  @override
  State<_ArrowButton> createState() => _ArrowButtonState();
}

class _ArrowButtonState extends State<_ArrowButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: enabled && _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Center(
            child: SizedBox.square(
              dimension: 16,
              child: CustomPaint(
                painter: ChevronPainter(enabled ? t.textDim : t.textFaint.withValues(alpha: .45), left: widget.left),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// [context]'s box in window coordinates.
Rect _rectOf(BuildContext context) {
  final box = context.findRenderObject() as RenderBox;
  return box.localToGlobal(Offset.zero) & box.size;
}

class _ActionGlyph extends CustomPainter {
  _ActionGlyph(this.glyph, this.color);
  final _Glyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    final w = size.width, c = size.center(Offset.zero);
    switch (glyph) {
      case _Glyph.plus:
        canvas.drawLine(Offset(c.dx, 2), Offset(c.dx, w - 2), paint);
        canvas.drawLine(Offset(2, c.dy), Offset(w - 2, c.dy), paint);
      case _Glyph.search:
        canvas.drawCircle(Offset(w * .43, w * .43), w * .3, paint);
        canvas.drawLine(Offset(w * .66, w * .66), Offset(w - 1.5, w - 1.5), paint);
    }
  }

  @override
  bool shouldRepaint(_ActionGlyph old) => old.glyph != glyph || old.color != color;
}

class _SidebarRow extends StatefulWidget {
  const _SidebarRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.highlighted,
    required this.first,
    required this.onTap,
    this.onNew,
  });

  final SidebarEntry entry;
  final bool selected, highlighted, first;
  final VoidCallback? onTap;
  final void Function(Rect anchor)? onNew;

  @override
  State<_SidebarRow> createState() => _SidebarRowState();
}

class _SidebarRowState extends State<_SidebarRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final e = widget.entry;
    final tappable = widget.onTap != null;
    final bg = widget.selected
        ? t.selected
        : (_hover && tappable || widget.highlighted ? t.hover : const Color(0x00000000));
    final label = e.header
        ? t.small.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.2, color: widget.first ? t.text : t.textFaint)
        : t.body.copyWith(
            color: widget.selected ? t.text : t.textDim,
            fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
          );
    final row = MouseRegion(
      cursor: tappable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: e.header ? 28 : 30,
          padding: EdgeInsets.only(left: TickityThemeTokens.s3 + e.depth * 14, right: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: bg,
            border: widget.highlighted ? Border.all(color: t.accent.withValues(alpha: 0.55), width: 1.5) : null,
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            children: [
              if (!e.header && e.target != null) ...[
                SizedBox.square(
                  dimension: 14,
                  child: CustomPaint(
                    painter: _GlyphPainter(
                      e.target!,
                      widget.selected ? t.accent : t.textFaint,
                      alert: e.target is ProblemsTarget && (e.count ?? 0) > 0 ? t.danger : null,
                    ),
                  ),
                ),
                const SizedBox(width: TickityThemeTokens.s3),
              ],
              Expanded(
                child: Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: label),
              ),
              if (widget.onNew != null && _hover)
                Builder(
                  builder: (context) => MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      key: ValueKey('team-new-${e.team}'),
                      behavior: HitTestBehavior.opaque,
                      onTap: () => widget.onNew!(_rectOf(context)),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: SizedBox.square(
                          dimension: 14,
                          child: CustomPaint(painter: _ActionGlyph(_Glyph.plus, t.textDim)),
                        ),
                      ),
                    ),
                  ),
                )
              else if (e.count != null && e.count! > 0)
                Text(
                  '${e.count}',
                  style: t.small.copyWith(
                    color: widget.selected ? t.textDim : t.textFaint,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    // Team headers get air above them; the workspace title (the first row) does not.
    return e.header && !widget.first
        ? Padding(
            padding: const EdgeInsets.only(top: TickityThemeTokens.s5),
            child: row,
          )
        : row;
  }
}

/// A 14px glyph for a sidebar target: inbox, projects, resources, problems.
class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.target, this.color, {this.alert});
  final NavTarget target;
  final Color color;
  final Color? alert;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = alert ?? color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeJoin = StrokeJoin.round
      ..strokeCap = StrokeCap.round;
    final w = size.width, c = size.center(Offset.zero);
    switch (target) {
      case TriageTarget():
        // An inbox tray.
        canvas.drawPath(
          Path()
            ..moveTo(1.5, w * .55)
            ..lineTo(w * .3, w * .55)
            ..lineTo(w * .38, w * .75)
            ..lineTo(w * .62, w * .75)
            ..lineTo(w * .7, w * .55)
            ..lineTo(w - 1.5, w * .55)
            ..lineTo(w * .82, w * .2)
            ..lineTo(w * .18, w * .2)
            ..close(),
          stroke,
        );
      case TeamProjectsTarget():
        // Two stacked layers.
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(1.5, 1.5, w * .66, w * .66), const Radius.circular(3)),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(w * .3, w * .3, w * .66 - 1.5, w * .66 - 1.5),
            const Radius.circular(3),
          ),
          stroke,
        );
      case TeamResourcesTarget():
        canvas.drawPath(
          Path()
            ..moveTo(w * .2, 1.5)
            ..lineTo(w * .62, 1.5)
            ..lineTo(w * .84, w * .3)
            ..lineTo(w * .84, w - 1.5)
            ..lineTo(w * .2, w - 1.5)
            ..close(),
          stroke,
        );
        canvas.drawLine(Offset(w * .36, w * .58), Offset(w * .68, w * .58), stroke);
      case ProblemsTarget():
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, 1.5)
            ..lineTo(w - 1.5, w - 2)
            ..lineTo(1.5, w - 2)
            ..close(),
          stroke,
        );
        canvas.drawLine(Offset(c.dx, w * .42), Offset(c.dx, w * .64), stroke);
      default:
        canvas.drawCircle(c, w / 2 - 1.5, stroke);
    }
  }

  @override
  bool shouldRepaint(_GlyphPainter old) => old.target != target || old.color != color || old.alert != alert;
}

/// The sidebar row a view belongs to: itself when it is a row, else its team's section (a project, milestone or
/// project issue → Projects; a Triage issue → Triage; a document → Resources, or Projects for a project's).
NavTarget sidebarSection(Workspace? ws, NavTarget at) {
  if (ws == null) return at;
  String? teamOfPath(String path) => ws.teams.values.where((t) => path.startsWith('${t.folder}/')).firstOrNull?.key;
  switch (at) {
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      return p == null ? at : TeamProjectsTarget(p.teamKey);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      if (i == null) return at;
      return i.projectId == null ? TriageTarget(i.teamKey) : TeamProjectsTarget(i.teamKey);
    case DocTarget(:final path):
      final team = teamOfPath(path);
      if (team == null) return at;
      return path.startsWith('${ws.team(team)!.folder}/Resources/')
          ? TeamResourcesTarget(team)
          : TeamProjectsTarget(team);
    default:
      return at;
  }
}

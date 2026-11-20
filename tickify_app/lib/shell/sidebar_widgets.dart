// The sidebar's pieces: rows, buttons, and the glyph for each target.
part of 'sidebar.dart';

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

enum _Glyph { plus, compose }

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
          duration: ThemeTokens.quick,
          width: 28,
          height: 28,
          decoration: BoxDecoration(
            color: enabled && _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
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
      case _Glyph.compose:
        // A square with its top right corner open, and a pencil coming in through it: make something new here.
        paint
          ..strokeWidth = 1.3
          ..strokeJoin = StrokeJoin.round;
        final u = w / 14;
        canvas.drawPath(
          Path()
            ..moveTo(7 * u, 2.5 * u)
            ..lineTo(3.5 * u, 2.5 * u)
            ..arcToPoint(Offset(2 * u, 4 * u), radius: Radius.circular(1.5 * u), clockwise: false)
            ..lineTo(2 * u, 10.5 * u)
            ..arcToPoint(Offset(3.5 * u, 12 * u), radius: Radius.circular(1.5 * u), clockwise: false)
            ..lineTo(10 * u, 12 * u)
            ..arcToPoint(Offset(11.5 * u, 10.5 * u), radius: Radius.circular(1.5 * u), clockwise: false)
            ..lineTo(11.5 * u, 7 * u),
          paint,
        );
        // The pencil: its body from the corner down to its point, and the short stroke of the point resting.
        canvas.drawPath(
          Path()
            ..moveTo(10.2 * u, 1.9 * u)
            ..lineTo(12.1 * u, 3.8 * u)
            ..lineTo(7.2 * u, 8.7 * u)
            ..lineTo(5 * u, 9 * u)
            ..lineTo(5.3 * u, 6.8 * u)
            ..close(),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(_ActionGlyph old) => old.glyph != glyph || old.color != color;
}

/// A row that goes somewhere: its glyph, name and count. In a pod ([inPod]) it sits right of the guide line.
class _SidebarRow extends StatefulWidget {
  const _SidebarRow({
    super.key,
    required this.entry,
    required this.selected,
    required this.highlighted,
    required this.onTap,
    this.inPod = false,
  });

  final SidebarEntry entry;
  final bool selected, highlighted, inPod;
  final VoidCallback? onTap;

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
    final label = t.body.copyWith(
      color: widget.selected ? t.text : t.textDim,
      fontWeight: widget.selected ? FontWeight.w600 : FontWeight.w400,
    );
    return MouseRegion(
      cursor: tappable ? SystemMouseCursors.click : SystemMouseCursors.basic,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 30,
          margin: EdgeInsets.only(left: widget.inPod ? _podRowInset : 0),
          padding: EdgeInsets.only(
            left: widget.inPod ? _glyphX + 14 + ThemeTokens.s3 - _podRowInset : _glyphX + (e.depth - 1) * 14,
            right: ThemeTokens.s3,
          ),
          decoration: BoxDecoration(
            color: bg,
            border: widget.highlighted ? Border.all(color: t.accent.withValues(alpha: 0.55), width: 1.5) : null,
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              if (e.target != null) ...[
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
                const SizedBox(width: ThemeTokens.s3),
              ],
              Expanded(
                child: Text(e.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: label),
              ),
              if (e.count != null && e.count! > 0)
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
  }
}

/// Where the workspace rows' glyphs start; a pod's mark (4 wider) is centred on the same column, its name starts where
/// theirs do.
const _glyphX = ThemeTokens.s3;

/// Where a pod's mark starts.
const _markX = _glyphX - 2;

/// The middle of a pod's mark, where its guide line runs.
const _guideX = _glyphX + 7;

/// Where a pod's rows start: past the guide line, their glyphs lined up with the pod's name.
const _podRowInset = _guideX + 8;

/// A section's name over its rows ("Pods"), with an [action] at the far right (+, for a new pod).
class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.label, {this.action});
  final String label;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(_markX, ThemeTokens.s5, ThemeTokens.s3 - 4, ThemeTokens.s1),
      child: SizedBox(
        height: 22,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: t.small.copyWith(fontWeight: FontWeight.w600, letterSpacing: 0.2, color: t.textFaint),
              ),
            ),
            ?action,
          ],
        ),
      ),
    );
  }
}

/// A small + beside a section's name: faint, filled in under the pointer.
class _LabelAction extends StatefulWidget {
  const _LabelAction({super.key, required this.label, required this.onTap});
  final String label;
  final VoidCallback onTap;

  @override
  State<_LabelAction> createState() => _LabelActionState();
}

class _LabelActionState extends State<_LabelAction> {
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
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? t.hover : const Color(0x00000000),
              borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
            ),
            child: SizedBox.square(
              dimension: 12,
              child: CustomPaint(painter: _ActionGlyph(_Glyph.plus, _hover ? t.text : t.textFaint)),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sidebar's foot: Problems and Settings at the left, the shortcuts sheet at the right. Problems
/// is a quiet mark while the workspace reads clean; when lint finds something it grows into a red pill with the count,
/// so it is hard to miss from any page.
class _Foot extends StatelessWidget {
  const _Foot({
    required this.current,
    required this.problems,
    required this.onSettings,
    required this.onProblems,
    required this.onShortcuts,
  });
  final NavTarget current;
  final int? problems;
  final VoidCallback? onSettings, onProblems, onShortcuts;

  @override
  Widget build(BuildContext context) {
    final n = problems ?? 0;
    return RepaintBoundary(
      key: const ValueKey('sidebar-foot'),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s2, ThemeTokens.s3, ThemeTokens.s3),
        child: Row(
          children: [
            // Problems first (it grows into a pill, giving room up before it would overflow), then Settings.
            Expanded(
              child: Row(
                children: [
                  Flexible(
                    child: AnimatedSize(
                      duration: const Duration(milliseconds: 220),
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.centerLeft,
                      child: n > 0
                          ? _ProblemsPill(
                              key: const ValueKey('sidebar-problems'),
                              count: n,
                              selected: current is ProblemsTarget,
                              onTap: onProblems,
                            )
                          : _FootButton(
                              key: const ValueKey('sidebar-problems'),
                              label: 'Problems',
                              target: const ProblemsTarget(),
                              selected: current is ProblemsTarget,
                              onTap: onProblems,
                            ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  _FootButton(
                    key: const ValueKey('sidebar-settings'),
                    label: 'Settings',
                    target: const SettingsTarget(),
                    selected: current is SettingsTarget,
                    onTap: onSettings,
                  ),
                ],
              ),
            ),
            MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                key: const ValueKey('sidebar-shortcuts'),
                behavior: HitTestBehavior.opaque,
                onTap: onShortcuts,
                child: Semantics(
                  button: true,
                  label: 'Keyboard shortcuts',
                  child: const Padding(padding: EdgeInsets.all(ThemeTokens.s1 + 2), child: TKbd('?')),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A square button in the foot: a target's glyph; the accent and a wash while its page is open.
class _FootButton extends StatefulWidget {
  const _FootButton({
    super.key,
    required this.label,
    required this.target,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final NavTarget target;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_FootButton> createState() => _FootButtonState();
}

class _FootButtonState extends State<_FootButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final color = widget.selected ? t.accent : (_hover ? t.text : t.textFaint);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          selected: widget.selected,
          label: widget.label,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: widget.selected ? t.selected : (_hover ? t.hover : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: SizedBox.square(dimension: 15, child: CustomPaint(painter: _GlyphPainter(widget.target, color))),
          ),
        ),
      ),
    );
  }
}

/// Problems when lint found some: a red pill with the warning mark and how many, brighter under the pointer.
class _ProblemsPill extends StatefulWidget {
  const _ProblemsPill({super.key, required this.count, required this.selected, required this.onTap});
  final int count;
  final bool selected;
  final VoidCallback? onTap;

  @override
  State<_ProblemsPill> createState() => _ProblemsPillState();
}

class _ProblemsPillState extends State<_ProblemsPill> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final on = _hover || widget.selected;
    final n = widget.count;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          selected: widget.selected,
          label: '$n ${n == 1 ? 'problem' : 'problems'}',
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 26,
            padding: const EdgeInsets.only(left: 8, right: 10),
            decoration: BoxDecoration(
              color: t.danger.withValues(alpha: on ? .2 : .12),
              border: Border.all(color: t.danger.withValues(alpha: on ? .55 : .35)),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(
                  dimension: 13,
                  child: CustomPaint(painter: _GlyphPainter(const ProblemsTarget(), t.danger, alert: t.danger)),
                ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    '$n ${n == 1 ? 'problem' : 'problems'}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(
                      color: t.danger,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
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

/// A pod: its header, and below it, while it is open, its rows beside a guide line from its mark. Opening and
/// folding grow and shrink it.
class _PodGroup extends StatelessWidget {
  const _PodGroup({super.key, required this.header, required this.rows});
  final Widget header;
  final List<Widget> rows;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: rows.isEmpty
                ? const SizedBox(width: double.infinity)
                : Padding(
                    padding: const EdgeInsets.only(top: 2, bottom: ThemeTokens.s2),
                    child: Stack(
                      children: [
                        Positioned(
                          left: _guideX,
                          top: 2,
                          bottom: 4,
                          child: Container(width: 1, color: t.border),
                        ),
                        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// A pod's header: its mark, its name and a chevron that turns as it opens. Folded, a dot says the page on screen is
/// inside it. Under the pointer, + (at the far right) makes something in it.
class _PodHeader extends StatefulWidget {
  const _PodHeader({
    super.key,
    required this.entry,
    required this.highlighted,
    required this.holdsCurrent,
    required this.onTap,
    required this.onNew,
  });
  final SidebarEntry entry;
  final bool highlighted, holdsCurrent;
  final VoidCallback onTap;
  final void Function(Rect anchor)? onNew;

  @override
  State<_PodHeader> createState() => _PodHeaderState();
}

class _PodHeaderState extends State<_PodHeader> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final e = widget.entry;
    final open = !e.collapsed;
    final strong = _hover || widget.holdsCurrent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Semantics(
          button: true,
          label: '${e.label}, ${open ? 'open' : 'folded'}',
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 30,
            padding: const EdgeInsets.only(left: _markX, right: ThemeTokens.s3),
            decoration: BoxDecoration(
              color: _hover || widget.highlighted ? t.hover : const Color(0x00000000),
              border: widget.highlighted ? Border.all(color: t.accent.withValues(alpha: 0.55), width: 1.5) : null,
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              children: [
                PodMark(name: e.label, podKey: e.pod!),
                // Its name starts where the rows' names above do.
                const SizedBox(width: _glyphX + 14 + ThemeTokens.s3 - _markX - 18),
                // The name and chevron take the room left; + (or the dot) sits at the far right.
                Expanded(
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          e.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.body.copyWith(color: strong ? t.text : t.textDim, fontWeight: FontWeight.w500),
                        ),
                      ),
                      const SizedBox(width: ThemeTokens.s1 + 2),
                      AnimatedRotation(
                        key: ValueKey('pod-chevron-${e.pod}'),
                        turns: open ? 0 : -.25,
                        duration: const Duration(milliseconds: 180),
                        curve: Curves.easeOutCubic,
                        child: AnimatedOpacity(
                          duration: ThemeTokens.quick,
                          opacity: _hover ? 1 : .55,
                          child: TChevronDown(color: t.textFaint, size: 8),
                        ),
                      ),
                    ],
                  ),
                ),
                if (widget.onNew != null && _hover)
                  Builder(
                    builder: (context) => MouseRegion(
                      cursor: SystemMouseCursors.click,
                      child: GestureDetector(
                        key: ValueKey('pod-new-${e.pod}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onNew!(_rectOf(context)),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: SizedBox.square(
                            dimension: 14,
                            child: CustomPaint(painter: _ActionGlyph(_Glyph.compose, t.textDim)),
                          ),
                        ),
                      ),
                    ),
                  )
                else if (widget.holdsCurrent)
                  Container(
                    key: ValueKey('pod-here-${e.pod}'),
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(color: t.accent, shape: BoxShape.circle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// A 14px glyph for a sidebar target: Triage's mark, projects, resources, problems, settings.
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
      case TriageTarget() || AllTriageTarget():
        // The Triage status's mark (a circle with opposing arrows), in the sidebar's colour.
        canvas.drawCircle(c, w / 2 - 1, stroke);
        final arrow = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round;
        final head = w * .12, top = w * .4, bottom = w * .6, left = w * .3, right = w * .7;
        canvas.drawLine(Offset(left, top), Offset(right, top), arrow);
        canvas.drawPath(
          Path()
            ..moveTo(right - head, top - head)
            ..lineTo(right, top)
            ..lineTo(right - head, top + head),
          arrow,
        );
        canvas.drawLine(Offset(right, bottom), Offset(left, bottom), arrow);
        canvas.drawPath(
          Path()
            ..moveTo(left + head, bottom - head)
            ..lineTo(left, bottom)
            ..lineTo(left + head, bottom + head),
          arrow,
        );
      case PodIssuesTarget() || AllIssuesTarget():
        // An issue: a ring with a filled half, like a status in progress.
        canvas.drawCircle(c, w / 2 - 1.2, stroke);
        canvas.drawPath(
          Path()
            ..moveTo(c.dx, c.dy - w * .24)
            ..arcTo(Rect.fromCircle(center: c, radius: w * .24), -1.5708, 3.1416, false)
            ..close(),
          Paint()..color = alert ?? color,
        );
      case PodProjectsTarget():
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
      case LibraryTarget():
        // Three books on a shelf, the last one leaning.
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(1.5, w * .14, w * .22, w * .72), const Radius.circular(1.5)),
          stroke,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * .3, w * .24, w * .2, w * .62), const Radius.circular(1.5)),
          stroke,
        );
        canvas.save();
        canvas.translate(w * .62, w * .86);
        canvas.rotate(-.32);
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(0, -w * .66, w * .2, w * .66), const Radius.circular(1.5)),
          stroke,
        );
        canvas.restore();
      case AgentsTarget():
        // A small robot: a rounded head with two eyes, and an antenna.
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(w * .16, w * .3, w * .68, w * .56), Radius.circular(w * .16)),
          stroke,
        );
        canvas.drawLine(Offset(c.dx, w * .3), Offset(c.dx, w * .14), stroke);
        canvas.drawCircle(Offset(c.dx, w * .1), w * .05, stroke);
        canvas.drawLine(Offset(w * .38, w * .52), Offset(w * .38, w * .62), stroke);
        canvas.drawLine(Offset(w * .62, w * .52), Offset(w * .62, w * .62), stroke);
      case NeedsAttentionTarget():
        // A bell.
        canvas.drawPath(
          Path()
            ..moveTo(w * .22, w * .7)
            ..lineTo(w * .78, w * .7)
            ..quadraticBezierTo(w * .7, w * .6, w * .7, w * .45)
            ..cubicTo(w * .7, w * .22, w * .3, w * .22, w * .3, w * .45)
            ..quadraticBezierTo(w * .3, w * .6, w * .22, w * .7)
            ..close(),
          stroke,
        );
        canvas.drawLine(Offset(w * .44, w * .84), Offset(w * .56, w * .84), stroke);
      case SettingsTarget():
        _GearPainter(color).paint(canvas, size);
      case WorkspaceTarget():
        // A house.
        canvas.drawPath(
          Path()
            ..moveTo(w * .14, w * .5)
            ..lineTo(c.dx, w * .14)
            ..lineTo(w * .86, w * .5)
            ..moveTo(w * .26, w * .4)
            ..lineTo(w * .26, w * .86)
            ..lineTo(w * .74, w * .86)
            ..lineTo(w * .74, w * .4),
          stroke,
        );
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

/// The workspace's name at the top of the sidebar: a click opens the workspace menu below it.
class _WorkspaceButton extends StatefulWidget {
  const _WorkspaceButton({super.key, required this.name, required this.onTap});
  final String name;
  final void Function(Rect anchor)? onTap;

  @override
  State<_WorkspaceButton> createState() => _WorkspaceButtonState();
}

class _WorkspaceButtonState extends State<_WorkspaceButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final onTap = widget.onTap;
    return MouseRegion(
      cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap == null ? null : () => onTap(_rectOf(context)),
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 36,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2),
          decoration: BoxDecoration(
            color: _hover && onTap != null ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              WorkspaceMark(widget.name),
              const SizedBox(width: ThemeTokens.s3),
              Flexible(
                child: Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body.copyWith(fontWeight: FontWeight.w600, color: t.text),
                ),
              ),
              const SizedBox(width: ThemeTokens.s1),
              RotatedBox(
                quarterTurns: 1,
                child: SizedBox.square(
                  dimension: 12,
                  child: CustomPaint(painter: ChevronPainter(t.textFaint, left: false)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

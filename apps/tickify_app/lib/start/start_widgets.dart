// The Start view's controls: the banner, the two action cards, the recent list, the Settings button, the version line.
part of 'start_view.dart';

/// "`folder` isn't a TickifyAI workspace yet." and the one thing to do about it.
class _NotWorkspaceBanner extends StatelessWidget {
  const _NotWorkspaceBanner({required this.folder, required this.onInit});
  final String folder;
  final VoidCallback onInit;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Center(
      child: Container(
        key: const ValueKey('read-only'),
        constraints: const BoxConstraints(maxWidth: 720),
        margin: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6),
        padding: const EdgeInsets.fromLTRB(ThemeTokens.s5, ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s3),
        decoration: BoxDecoration(
          color: t.warning.withValues(alpha: .12),
          border: Border.all(color: t.warning.withValues(alpha: .45)),
          borderRadius: BorderRadius.circular(99),
        ),
        child: Row(
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: t.warning, shape: BoxShape.circle),
            ),
            const SizedBox(width: ThemeTokens.s3),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: folder,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const TextSpan(text: ' isn\'t a TickifyAI workspace yet.'),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body,
              ),
            ),
            const SizedBox(width: ThemeTokens.s3),
            TButton(
              'Make it a workspace',
              key: const ValueKey('banner-init'),
              kind: ButtonKind.primary,
              onPressed: onInit,
            ),
          ],
        ),
      ),
    );
  }
}

enum _CardGlyph { folder, create }

/// A large choice: a glyph in a soft tile, a title, a line, and its shortcut. Lifts and glows on hover.
class _ActionCard extends StatefulWidget {
  const _ActionCard({
    super.key,
    required this.glyph,
    required this.title,
    required this.subtitle,
    required this.shortcut,
    this.onTap,
    this.primary = false,
  });
  final _CardGlyph glyph;
  final String title, subtitle, shortcut;
  final VoidCallback? onTap;
  final bool primary;

  @override
  State<_ActionCard> createState() => _ActionCardState();
}

class _ActionCardState extends State<_ActionCard> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final on = _hover && widget.onTap != null;
    return MouseRegion(
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
          transform: Matrix4.translationValues(0, on ? -3 : 0, 0),
          padding: const EdgeInsets.all(ThemeTokens.s5),
          decoration: BoxDecoration(
            color: t.raised.withValues(alpha: .86),
            border: Border.all(color: on || widget.primary ? t.accent.withValues(alpha: on ? .7 : .4) : t.border),
            borderRadius: BorderRadius.circular(ThemeTokens.radiusLg + 4),
            boxShadow: [
              BoxShadow(
                color: (on ? t.accent : const Color(0xFF000000)).withValues(alpha: on ? .22 : .12),
                blurRadius: on ? 28 : 16,
                offset: Offset(0, on ? 12 : 6),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      gradient: widget.primary
                          ? LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [t.accent, hueShift(t.accent, 36)],
                            )
                          : null,
                      color: widget.primary ? null : t.accent.withValues(alpha: .14),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: CustomPaint(
                      painter: _CardGlyphPainter(widget.glyph, widget.primary ? const Color(0xFFFFFFFF) : t.accent),
                    ),
                  ),
                  const Spacer(),
                  TKbd(widget.shortcut),
                ],
              ),
              const SizedBox(height: ThemeTokens.s4),
              Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.heading.copyWith(fontSize: 15)),
              const SizedBox(height: ThemeTokens.s1),
              Text(widget.subtitle, style: t.dim, maxLines: 1, overflow: TextOverflow.ellipsis),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardGlyphPainter extends CustomPainter {
  _CardGlyphPainter(this.glyph, this.color);
  final _CardGlyph glyph;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final s = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final w = size.width;
    switch (glyph) {
      case _CardGlyph.folder:
        canvas.drawPath(
          Path()
            ..moveTo(w * .27, w * .32)
            ..lineTo(w * .43, w * .32)
            ..lineTo(w * .49, w * .38)
            ..lineTo(w * .73, w * .38)
            ..lineTo(w * .73, w * .68)
            ..lineTo(w * .27, w * .68)
            ..close(),
          s,
        );
      case _CardGlyph.create:
        canvas
          ..drawLine(Offset(w * .5, w * .32), Offset(w * .5, w * .68), s)
          ..drawLine(Offset(w * .32, w * .5), Offset(w * .68, w * .5), s);
    }
  }

  @override
  bool shouldRepaint(_CardGlyphPainter old) => old.glyph != glyph || old.color != color;
}

/// The workspaces opened before: a click reopens one; × forgets it.
class _Recent extends StatelessWidget {
  const _Recent({required this.roots, required this.onOpen, required this.onForget});
  final List<String> roots;
  final ValueChanged<String> onOpen, onForget;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      key: const ValueKey('start-recent'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: ThemeTokens.s3, bottom: ThemeTokens.s2),
          child: Text(
            'RECENT',
            style: t.small.copyWith(fontSize: 10, letterSpacing: 1.4, fontWeight: FontWeight.w600, color: t.textFaint),
          ),
        ),
        for (final r in roots) _RecentRow(root: r, onOpen: () => onOpen(r), onForget: () => onForget(r)),
      ],
    );
  }
}

class _RecentRow extends StatefulWidget {
  const _RecentRow({required this.root, required this.onOpen, required this.onForget});
  final String root;
  final VoidCallback onOpen, onForget;

  @override
  State<_RecentRow> createState() => _RecentRowState();
}

class _RecentRowState extends State<_RecentRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final home = Platform.environment['HOME'];
    final parent = p.dirname(widget.root);
    final where = home != null && parent.startsWith(home) ? '~${parent.substring(home.length)}' : parent;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey('recent-${widget.root}'),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onOpen,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: _hover ? t.hover : null,
            borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
          ),
          child: Row(
            children: [
              Container(
                width: 22,
                height: 22,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.accent.withValues(alpha: .14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  p.basename(widget.root).characters.first.toUpperCase(),
                  style: t.small.copyWith(color: t.accent, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: ThemeTokens.s3),
              Text(p.basename(widget.root), style: t.body.copyWith(fontWeight: FontWeight.w500)),
              const SizedBox(width: ThemeTokens.s3),
              Expanded(
                child: Text(
                  where,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.small.copyWith(color: t.textFaint),
                ),
              ),
              if (_hover)
                GestureDetector(
                  key: ValueKey('forget-${widget.root}'),
                  behavior: HitTestBehavior.opaque,
                  onTap: widget.onForget,
                  child: Padding(
                    padding: const EdgeInsets.all(ThemeTokens.s2),
                    child: Text('×', style: t.body.copyWith(color: t.textFaint, fontSize: 15)),
                  ),
                )
              else
                Text('↵', style: t.small.copyWith(color: t.textFaint)),
            ],
          ),
        ),
      ),
    );
  }
}

/// A round, quiet icon button (Settings' gear).
class _GhostIcon extends StatefulWidget {
  const _GhostIcon({super.key, required this.tooltip, required this.onTap});
  final String tooltip;
  final VoidCallback onTap;

  @override
  State<_GhostIcon> createState() => _GhostIconState();
}

class _GhostIconState extends State<_GhostIcon> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Semantics(
      label: widget.tooltip,
      button: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
            decoration: BoxDecoration(
              color: _hover ? t.hover : null,
              border: Border.all(color: _hover ? t.border : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 15, child: CustomPaint(painter: _GearPainter(t.textDim))),
                const SizedBox(width: ThemeTokens.s2),
                Text(widget.tooltip, style: t.small.copyWith(fontSize: 12, color: t.textDim)),
              ],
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
    final c = size.center(Offset.zero), w = size.width;
    final s = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(c, w * .2, s);
    for (var k = 0; k < 8; k++) {
      final a = k * math.pi / 4;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(c + d * (w * .34), c + d * (w * .46), s);
    }
    canvas.drawCircle(c, w * .34, s..strokeWidth = 1.2);
  }

  @override
  bool shouldRepaint(_GearPainter old) => old.color != color;
}

/// The version, from pubspec.yaml.
class _VersionLine extends StatefulWidget {
  const _VersionLine({required this.t});
  final ThemeTokens t;

  @override
  State<_VersionLine> createState() => _VersionLineState();
}

class _VersionLineState extends State<_VersionLine> {
  var _v = appVersionNow;

  @override
  void initState() {
    super.initState();
    if (_v == null) {
      appVersion().then((v) {
        if (mounted && v != null) setState(() => _v = v);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Text(
    _v == null
        ? 'Your work stays in Markdown files you own.'
        : 'Version ${_v!.version} · your work stays in Markdown files you own.',
    textAlign: TextAlign.center,
    style: widget.t.small.copyWith(color: widget.t.textFaint),
  );
}

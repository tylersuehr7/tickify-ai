import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../application/version.dart';
import '../state/actions.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'settings_page.dart';
import 'shell_scope.dart';

/// Whether the app shows the Start view: no folder is open, or the open one isn't a workspace yet. (A workspace from
/// a newer TickifyAI is a workspace: it opens in the shell, read-only.)
bool showsStart(WorkspaceController c) {
  final ws = c.workspace;
  return ws == null || (!ws.info.writable && ws.info.canInitialize);
}

/// Whether the backdrop drifts: not under `flutter test` (an endless animation never settles), not with reduced motion.
bool _ambientMotion(BuildContext context) =>
    !Platform.environment.containsKey('FLUTTER_TEST') && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

/// The first thing you see: open a workspace, make one, or reopen a recent one, over a slowly drifting backdrop. When
/// the open folder isn't a workspace yet, a banner offers to make it one. No sidebar and no search: there is nothing
/// to navigate until a workspace is open. Settings (appearance) is a click away, top right.
class StartView extends StatefulWidget {
  /// Creates the view.
  const StartView({
    super.key,
    required this.controller,
    required this.nav,
    required this.onInit,
    required this.onCreated,
  });

  /// App state.
  final WorkspaceController controller;

  /// Navigation (Settings' links).
  final Nav nav;

  /// Make the open folder a workspace (the shell's dialog).
  final VoidCallback onInit;

  /// A new workspace was made: the next step (its first team).
  final VoidCallback onCreated;

  @override
  State<StartView> createState() => _StartViewState();
}

class _StartViewState extends State<StartView> with TickerProviderStateMixin {
  late final _intro = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..forward();
  late final _ambient = AnimationController(vsync: this, duration: const Duration(seconds: 28));
  ShellScope? _scope;
  var _settings = false;
  String? _error;

  WorkspaceController get _c => widget.controller;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = ShellScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.keys.value = _onKey);
    if (_ambientMotion(context)) {
      if (!_ambient.isAnimating) _ambient.repeat();
    } else {
      _ambient.stop();
    }
  }

  @override
  void dispose() {
    if (_scope?.keys.value == _onKey) _scope?.keys.value = null;
    _intro.dispose();
    _ambient.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(LogicalKeyboardKey k) {
    final meta = HardwareKeyboard.instance.isMetaPressed;
    if (_settings && k == LogicalKeyboardKey.escape) {
      setState(() => _settings = false);
    } else if (meta && k == LogicalKeyboardKey.comma) {
      setState(() => _settings = true);
    } else if (meta && k == LogicalKeyboardKey.keyO && !_settings) {
      unawaited(_open());
    } else if (meta && k == LogicalKeyboardKey.keyN && !_settings) {
      unawaited(_create());
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  // The view goes away as soon as the folder is a workspace (the shell takes over), so what comes after an open or a
  // create must not depend on it still being mounted.

  Future<void> _openAt(String folder) async {
    final c = _c, nav = widget.nav;
    setState(() => _error = null);
    await c.open(folder);
    nav.go(const WorkspaceTarget());
    if (c.error != null && mounted) setState(() => _error = 'Could not open ${p.basename(folder)}: ${c.error}');
  }

  Future<void> _open() async {
    final dir = await pickFolder();
    if (dir != null) await _openAt(dir);
  }

  Future<void> _create() async {
    final dir = await pickNewFolder();
    if (dir == null) return;
    final c = _c, nav = widget.nav, onCreated = widget.onCreated;
    setState(() => _error = null);
    final problem = await c.createWorkspace(dir);
    if (problem != null) {
      if (mounted) setState(() => _error = problem);
      return;
    }
    nav.go(const WorkspaceTarget());
    c.notice.value = Notice('${p.basename(dir)} is ready. Make its first team.');
    onCreated();
  }

  /// [child] fading and rising in over [from]–[to] of the intro.
  Widget _enter(double from, double to, Widget child) {
    final a = CurvedAnimation(
      parent: _intro,
      curve: Interval(from, to, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: a,
      builder: (context, child) => Opacity(
        opacity: a.value,
        child: Transform.translate(offset: Offset(0, 16 * (1 - a.value)), child: child),
      ),
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final ws = _c.workspace;
        final folder = ws != null && ws.info.canInitialize ? p.basename(_c.root ?? '') : null;
        return Container(
          key: const ValueKey('start'),
          color: t.chrome,
          child: Stack(
            children: [
              Positioned.fill(
                child: RepaintBoundary(child: CustomPaint(painter: _Backdrop(t, _ambient))),
              ),
              Positioned.fill(
                child: RepaintBoundary(child: CustomPaint(painter: _DotGrid(t))),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The titlebar row: room for the window buttons, then Back or Settings.
                  SizedBox(
                    height: TickityThemeTokens.titlebar + 12,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(84, 8, TickityThemeTokens.s5, 0),
                      child: Row(
                        children: [
                          if (_settings)
                            TButton(
                              '←  Back',
                              key: const ValueKey('start-back'),
                              kind: ButtonKind.ghost,
                              shortcut: 'esc',
                              onPressed: () => setState(() => _settings = false),
                            ),
                          const Spacer(),
                          if (!_settings)
                            _enter(
                              .5,
                              1,
                              _GhostIcon(
                                key: const ValueKey('start-settings'),
                                tooltip: 'Settings',
                                onTap: () => setState(() => _settings = true),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (folder != null && !_settings)
                    _enter(.35, .8, _NotWorkspaceBanner(folder: folder, onInit: widget.onInit)),
                  Expanded(
                    child: _settings
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(
                              TickityThemeTokens.canvasInset,
                              0,
                              TickityThemeTokens.canvasInset,
                              TickityThemeTokens.canvasInset,
                            ),
                            child: Container(
                              key: const ValueKey('start-settings-page'),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: t.bg,
                                border: Border.all(color: t.border),
                                borderRadius: BorderRadius.circular(TickityThemeTokens.radiusCanvas),
                                boxShadow: TickityThemeTokens.canvasShadow,
                              ),
                              child: SettingsPage(controller: _c, nav: widget.nav),
                            ),
                          )
                        : _hero(context, t),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _hero(BuildContext context, TickityThemeTokens t) {
    final recent = [
      for (final r in _c.recentRoots())
        if (r != _c.root || (_c.workspace?.info.writable ?? false)) r,
    ];
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          if (box.maxWidth > 1180) ..._floatingCards(box.biggest, t),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6, vertical: TickityThemeTokens.s5),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _enter(0, .45, _FloatingMark(motion: _ambient, accent: t.accent)),
                    const SizedBox(height: TickityThemeTokens.s6),
                    _enter(
                      .12,
                      .55,
                      Text(
                        'TickifyAI',
                        key: const ValueKey('start-title'),
                        style: t.title.copyWith(fontSize: 46, letterSpacing: -1.2, height: 1.05),
                      ),
                    ),
                    const SizedBox(height: TickityThemeTokens.s4),
                    _enter(
                      .2,
                      .62,
                      Text(
                        'Plan and track work as plain Markdown, in a folder you own.\nOffline, fast, and ready for AI agents.',
                        textAlign: TextAlign.center,
                        style: t.dim.copyWith(fontSize: 15, height: 1.55),
                      ),
                    ),
                    const SizedBox(height: TickityThemeTokens.s6 + 12),
                    _enter(
                      .3,
                      .75,
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _ActionCard(
                                key: const ValueKey('start-open'),
                                glyph: _CardGlyph.folder,
                                title: 'Open a workspace',
                                subtitle: 'A folder you already track work in',
                                shortcut: '⌘O',
                                onTap: _c.loading ? null : _open,
                              ),
                            ),
                            const SizedBox(width: TickityThemeTokens.s4),
                            Expanded(
                              child: _ActionCard(
                                key: const ValueKey('start-create'),
                                glyph: _CardGlyph.create,
                                title: 'Create a workspace',
                                subtitle: 'Start fresh in a new folder',
                                shortcut: '⌘N',
                                primary: true,
                                onTap: _c.loading ? null : _create,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_c.loading || _error != null) ...[
                      const SizedBox(height: TickityThemeTokens.s4),
                      if (_c.loading)
                        Text('Opening…', key: const ValueKey('start-loading'), style: t.dim)
                      else
                        TText(_error!, key: const ValueKey('start-error'), color: t.danger, maxLines: 3),
                    ],
                    if (recent.isNotEmpty) ...[
                      const SizedBox(height: TickityThemeTokens.s6 + 8),
                      _enter(
                        .45,
                        .9,
                        _Recent(roots: recent, onOpen: (r) => unawaited(_openAt(r)), onForget: _c.forgetRecent),
                      ),
                    ],
                    const SizedBox(height: TickityThemeTokens.s6 + 8),
                    _enter(.6, 1, _VersionLine(t: t)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Mock issue cards drifting around the hero: what the app is about, at a glance.
  List<Widget> _floatingCards(Size size, TickityThemeTokens t) {
    final c = size.center(Offset.zero);
    final cards = [
      // Clear of the 600-wide column in the middle (cards are 210 wide).
      (Offset(-560, -190), -.06, 'Todo', 0.0, .72),
      (Offset(350, -230), .05, 'In Progress', 1.3, .58),
      (Offset(-540, 130), .04, 'In Review', 2.4, .5),
      (Offset(360, 100), -.05, 'Done', 3.6, .66),
    ];
    return [
      for (final (k, (at, tilt, status, phase, width)) in cards.indexed)
        Positioned(
          left: c.dx + at.dx,
          top: c.dy + at.dy,
          child: _enter(
            .35 + k * .08,
            .85 + k * .03,
            AnimatedBuilder(
              animation: _ambient,
              builder: (context, child) {
                final a = _ambient.value * 2 * math.pi + phase;
                return Transform.translate(
                  offset: Offset(math.cos(a) * 6, math.sin(a * 2) * 8),
                  child: Transform.rotate(angle: tilt + math.sin(a) * .015, child: child),
                );
              },
              child: _MockCard(status: status, line: width),
            ),
          ),
        ),
    ];
  }
}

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
        margin: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6),
        padding: const EdgeInsets.fromLTRB(
          TickityThemeTokens.s5,
          TickityThemeTokens.s3,
          TickityThemeTokens.s3,
          TickityThemeTokens.s3,
        ),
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
            const SizedBox(width: TickityThemeTokens.s3),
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
            const SizedBox(width: TickityThemeTokens.s3),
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
          padding: const EdgeInsets.all(TickityThemeTokens.s5),
          decoration: BoxDecoration(
            color: t.raised.withValues(alpha: .86),
            border: Border.all(color: on || widget.primary ? t.accent.withValues(alpha: on ? .7 : .4) : t.border),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg + 4),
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
                              colors: [t.accent, _hue(t.accent, 36)],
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
              const SizedBox(height: TickityThemeTokens.s4),
              Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.heading.copyWith(fontSize: 15)),
              const SizedBox(height: TickityThemeTokens.s1),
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
          padding: const EdgeInsets.only(left: TickityThemeTokens.s3, bottom: TickityThemeTokens.s2),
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
          duration: TickityThemeTokens.quick,
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
          decoration: BoxDecoration(
            color: _hover ? t.hover : null,
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius + 2),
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
              const SizedBox(width: TickityThemeTokens.s3),
              Text(p.basename(widget.root), style: t.body.copyWith(fontWeight: FontWeight.w500)),
              const SizedBox(width: TickityThemeTokens.s3),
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
                    padding: const EdgeInsets.all(TickityThemeTokens.s2),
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
            duration: TickityThemeTokens.quick,
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
            decoration: BoxDecoration(
              color: _hover ? t.hover : null,
              border: Border.all(color: _hover ? t.border : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(99),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox.square(dimension: 15, child: CustomPaint(painter: _GearPainter(t.textDim))),
                const SizedBox(width: TickityThemeTokens.s2),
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

/// The app's mark (a ticket with a check on an accent tile), floating gently over a glow.
class _FloatingMark extends StatelessWidget {
  const _FloatingMark({required this.motion, required this.accent});
  final Animation<double> motion;
  final Color accent;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: motion,
    builder: (context, child) =>
        Transform.translate(offset: Offset(0, math.sin(motion.value * 2 * math.pi * 3) * 5), child: child),
    child: SizedBox(
      key: const ValueKey('start-mark'),
      width: 132,
      height: 132,
      child: CustomPaint(painter: _MarkPainter(accent)),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.accent);
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    // The glow.
    canvas.drawCircle(
      c,
      size.width * .62,
      Paint()
        ..shader = RadialGradient(colors: [accent.withValues(alpha: .38), accent.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.width * .62)),
    );
    // The tile.
    const side = 92.0;
    final tile = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c, width: side, height: side),
      const Radius.circular(26),
    );
    canvas.drawRRect(
      tile.shift(const Offset(0, 10)),
      Paint()
        ..color = accent.withValues(alpha: .45)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 18),
    );
    canvas.drawRRect(
      tile,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.lerp(accent, const Color(0xFFFFFFFF), .22)!,
            Color.lerp(accent, const Color(0xFF0B0820), .45)!,
          ],
        ).createShader(tile.outerRect),
    );
    canvas.drawRRect(
      tile.deflate(.8),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x40FFFFFF),
    );
    // A tilted ticket with notches and a check.
    canvas
      ..save()
      ..translate(c.dx, c.dy)
      ..rotate(-.14);
    const tw = 54.0, th = 40.0;
    final ticket = Path()
      ..addRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(-tw / 2, -th / 2, tw, th), const Radius.circular(7)));
    final notches = Path()
      ..addOval(Rect.fromCircle(center: const Offset(-tw / 2, 4), radius: 5))
      ..addOval(Rect.fromCircle(center: const Offset(tw / 2, 4), radius: 5));
    canvas.drawPath(Path.combine(PathOperation.difference, ticket, notches), Paint()..color = const Color(0xFFFFFFFF));
    final dash = Paint()
      ..color = accent.withValues(alpha: .35)
      ..strokeWidth = 1.4;
    for (var x = -tw / 2 + 9; x < tw / 2 - 6; x += 6) {
      canvas.drawLine(Offset(x, 4), Offset(x + 3, 4), dash);
    }
    canvas.drawPath(
      Path()
        ..moveTo(-9, -8)
        ..lineTo(-3, -2)
        ..lineTo(9, -13),
      Paint()
        ..color = accent
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
    final line = Paint()
      ..color = const Color(0x33000000)
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    canvas
      ..drawLine(const Offset(-16, 11), const Offset(12, 11), line)
      ..restore();
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.accent != accent;
}

/// A miniature issue card: a status ring, a title bar and a meta line.
class _MockCard extends StatelessWidget {
  const _MockCard({required this.status, required this.line});
  final String status;
  final double line;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    Widget bar(double w, double h, Color c) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(h)),
    );
    return Opacity(
      opacity: .8,
      child: Container(
        width: 210,
        padding: const EdgeInsets.all(TickityThemeTokens.s4),
        decoration: BoxDecoration(
          color: t.raised.withValues(alpha: .8),
          border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(14),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 12))],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                StatusIcon(status),
                const SizedBox(width: TickityThemeTokens.s3),
                bar(210 * line - 70, 7, t.text.withValues(alpha: .55)),
              ],
            ),
            const SizedBox(height: TickityThemeTokens.s3),
            Row(
              children: [
                bar(34, 5, t.textFaint.withValues(alpha: .6)),
                const SizedBox(width: TickityThemeTokens.s2),
                bar(48, 5, t.accent.withValues(alpha: .55)),
                const Spacer(),
                bar(18, 5, t.textFaint.withValues(alpha: .4)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// The version, from pubspec.yaml.
class _VersionLine extends StatefulWidget {
  const _VersionLine({required this.t});
  final TickityThemeTokens t;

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

/// [c] turned [degrees] round the colour wheel.
Color _hue(Color c, double degrees) {
  final h = HSLColor.fromColor(c);
  return h.withHue((h.hue + degrees) % 360).toColor();
}

/// Soft blobs of the accent and its neighbouring hues, drifting slowly.
class _Backdrop extends CustomPainter {
  _Backdrop(this.t, this.motion) : super(repaint: motion);
  final TickityThemeTokens t;
  final Animation<double> motion;

  @override
  void paint(Canvas canvas, Size size) {
    final dark = t.brightness == Brightness.dark;
    final a = motion.value * 2 * math.pi;
    final r = math.max(size.width, size.height);
    final blobs = [
      (Offset(.28 + .06 * math.cos(a), .3 + .05 * math.sin(a)), .55, t.accent, dark ? .2 : .16),
      (Offset(.74 + .05 * math.sin(a + 1), .36 + .07 * math.cos(a + 1)), .5, _hue(t.accent, 48), dark ? .14 : .12),
      (Offset(.55 + .07 * math.cos(a + 2.4), .82 + .04 * math.sin(a + 2.4)), .6, _hue(t.accent, -52), dark ? .12 : .1),
    ];
    for (final (at, radius, color, alpha) in blobs) {
      final c = Offset(at.dx * size.width, at.dy * size.height);
      canvas.drawCircle(
        c,
        r * radius,
        Paint()
          ..shader = RadialGradient(
            colors: [
              color.withValues(alpha: alpha),
              color.withValues(alpha: 0),
            ],
          ).createShader(Rect.fromCircle(center: c, radius: r * radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_Backdrop old) => old.t != t;
}

/// A faint dot grid that fades out toward the edges.
class _DotGrid extends CustomPainter {
  _DotGrid(this.t);
  final TickityThemeTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    const step = 26.0;
    final c = size.center(Offset.zero);
    final reach = size.shortestSide * .75;
    final paint = Paint();
    for (var y = step / 2; y < size.height; y += step) {
      for (var x = step / 2; x < size.width; x += step) {
        final d = (Offset(x, y) - c).distance / reach;
        if (d >= 1) continue;
        paint.color = t.text.withValues(alpha: .07 * (1 - d) * (1 - d));
        canvas.drawCircle(Offset(x, y), 1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => old.t != t;
}

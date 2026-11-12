import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../application/version.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../settings/settings_page.dart';
import '../shell/nav.dart';
import '../shell/shell_scope.dart';
import 'start_view_model.dart';

part 'start_widgets.dart';
part 'start_scenery.dart';

/// The first thing you see: open a workspace, make one, or reopen a recent one, over a slowly drifting backdrop. When
/// the open folder isn't a workspace yet, a banner offers to make it one. No sidebar and no search: there is nothing
/// to navigate until a workspace is open. Settings (appearance) is a click away, top right.
class StartView extends StatefulWidget {
  /// Creates the view.
  const StartView({
    super.key,
    required this.repository,
    required this.nav,
    required this.onInit,
    required this.onCreated,
  });

  /// The workspace.
  final WorkspaceRepository repository;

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
  MainViewKeys? _scope;
  late var _vm = _makeModel();

  StartViewModel _makeModel() =>
      StartViewModel(repository: widget.repository, nav: widget.nav, onCreated: widget.onCreated);

  @override
  void didUpdateWidget(StartView old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository || old.nav != widget.nav) {
      _vm.dispose();
      _vm = _makeModel();
    }
  }

  WorkspaceRepository get _c => widget.repository;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = MainViewKeys.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.handler.value = _onKey);
    if (ambientMotion(context)) {
      if (!_ambient.isAnimating) _ambient.repeat();
    } else {
      _ambient.stop();
    }
  }

  @override
  void dispose() {
    if (_scope?.handler.value == _onKey) _scope?.handler.value = null;
    _vm.dispose();
    _intro.dispose();
    _ambient.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(LogicalKeyboardKey k) => _vm.onKey(k, meta: HardwareKeyboard.instance.isMetaPressed);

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
      listenable: Listenable.merge([_vm, _c, _c.recents]),
      builder: (context, _) {
        final folder = _vm.folderToConvert;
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
                    height: ThemeTokens.titlebar + 12,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(84, 8, ThemeTokens.s5, 0),
                      child: Row(
                        children: [
                          if (_vm.settingsOpen)
                            TButton(
                              '←  Back',
                              key: const ValueKey('start-back'),
                              kind: ButtonKind.ghost,
                              shortcut: 'esc',
                              onPressed: () => _vm.showSettings(false),
                            ),
                          const Spacer(),
                          if (!_vm.settingsOpen)
                            _enter(
                              .5,
                              1,
                              _GhostIcon(
                                key: const ValueKey('start-settings'),
                                tooltip: 'Settings',
                                onTap: () => _vm.showSettings(true),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  if (folder != null && !_vm.settingsOpen)
                    _enter(.35, .8, _NotWorkspaceBanner(folder: folder, onInit: widget.onInit)),
                  Expanded(
                    child: _vm.settingsOpen
                        ? Padding(
                            padding: const EdgeInsets.fromLTRB(
                              ThemeTokens.canvasInset,
                              0,
                              ThemeTokens.canvasInset,
                              ThemeTokens.canvasInset,
                            ),
                            child: Container(
                              key: const ValueKey('start-settings-page'),
                              clipBehavior: Clip.antiAlias,
                              decoration: BoxDecoration(
                                color: t.bg,
                                border: Border.all(color: t.border),
                                borderRadius: BorderRadius.circular(ThemeTokens.radiusCanvas),
                                boxShadow: ThemeTokens.canvasShadow,
                              ),
                              child: SettingsPage(repository: _c, nav: widget.nav),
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

  Widget _hero(BuildContext context, ThemeTokens t) {
    final recent = _vm.recent;
    return LayoutBuilder(
      builder: (context, box) => Stack(
        children: [
          if (box.maxWidth > 1180) ..._floatingCards(box.biggest, t),
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s5),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 600),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _enter(0, .45, _FloatingMark(motion: _ambient, accent: t.accent)),
                    const SizedBox(height: ThemeTokens.s6),
                    _enter(
                      .12,
                      .55,
                      Text(
                        'TickifyAI',
                        key: const ValueKey('start-title'),
                        style: t.title.copyWith(fontSize: 46, letterSpacing: -1.2, height: 1.05),
                      ),
                    ),
                    const SizedBox(height: ThemeTokens.s4),
                    _enter(
                      .2,
                      .62,
                      Text(
                        'Plan and track work as plain Markdown, in a folder you own.\nOffline, fast, and ready for AI agents.',
                        textAlign: TextAlign.center,
                        style: t.dim.copyWith(fontSize: 15, height: 1.55),
                      ),
                    ),
                    const SizedBox(height: ThemeTokens.s6 + 12),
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
                                onTap: _vm.busy ? null : _vm.pickAndOpen,
                              ),
                            ),
                            const SizedBox(width: ThemeTokens.s4),
                            Expanded(
                              child: _ActionCard(
                                key: const ValueKey('start-create'),
                                glyph: _CardGlyph.create,
                                title: 'Create a workspace',
                                subtitle: 'Start fresh in a new folder',
                                shortcut: '⌘N',
                                primary: true,
                                onTap: _vm.busy ? null : _vm.pickAndCreate,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (_vm.busy || _vm.error != null) ...[
                      const SizedBox(height: ThemeTokens.s4),
                      if (_vm.busy)
                        Text('Opening…', key: const ValueKey('start-loading'), style: t.dim)
                      else
                        TText(_vm.error!, key: const ValueKey('start-error'), color: t.danger, maxLines: 3),
                    ],
                    if (recent.isNotEmpty) ...[
                      const SizedBox(height: ThemeTokens.s6 + 8),
                      _enter(
                        .45,
                        .9,
                        _Recent(roots: recent, onOpen: (r) => unawaited(_vm.open(r)), onForget: _vm.forget),
                      ),
                    ],
                    const SizedBox(height: ThemeTokens.s6 + 8),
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
  List<Widget> _floatingCards(Size size, ThemeTokens t) {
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

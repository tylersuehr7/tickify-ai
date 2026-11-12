import 'dart:async';

import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../data/platform.dart';
import '../shell/shell_scope.dart';
import 'mermaid_style.dart';

/// A builder for [MarkdownView.codeBlock]: ```mermaid blocks are drawn as diagrams.
Widget? diagramBlocks(String language, String code) =>
    language == 'mermaid' ? MermaidDiagram(code, key: ValueKey('mermaid-${code.hashCode}')) : null;

/// The code of a ```mermaid fenced block [text] (one block's Markdown), or null when it is not one.
String? mermaidSource(String text) {
  final m = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*mermaid\s*\n([\s\S]*?)(\n {0,3}\1\s*)?$').firstMatch(text);
  return m?[2];
}

/// The last diagrams drawn, by theme, scale and code, so a note re-rendered (a keystroke elsewhere) does not draw
/// them again.
final _drawn = <String, MermaidImage>{};

String _cacheKey(String code, MermaidTheme theme, double scale) => '${theme.key}\u0000$scale\u0000$code';

/// [code] as already drawn in [theme] at [scale], or null.
MermaidImage? drawnDiagram(String code, MermaidTheme theme, {double scale = 1}) =>
    _drawn[_cacheKey(code, theme, scale)];

/// Draws [code] in [theme] at [scale] (or takes it from the last 64 drawn).
Future<MermaidImage> drawDiagram(String code, MermaidTheme theme, {double scale = 1}) async {
  final key = _cacheKey(code, theme, scale);
  if (_drawn[key] case final hit?) return hit;
  final drawn = await renderMermaid(code, theme: theme, scale: scale);
  if (drawn.png != null) {
    _drawn[key] = drawn;
    if (_drawn.length > 64) _drawn.remove(_drawn.keys.first);
  }
  return drawn;
}

/// Mermaid [code] drawn as a diagram on a card, centered, at its own size or smaller to fit; the expand button (on
/// hover) opens it full screen to zoom. While a new version is being drawn (after [debounce], when it is typed), the
/// last one stays; a mistake in the code shows what Mermaid says about it.
class MermaidDiagram extends StatefulWidget {
  /// Draws [code].
  const MermaidDiagram(this.code, {super.key, this.debounce = Duration.zero});

  /// The diagram's Mermaid source.
  final String code;

  /// How long typing must pause before it is drawn again.
  final Duration debounce;

  @override
  State<MermaidDiagram> createState() => _MermaidDiagramState();
}

class _MermaidDiagramState extends State<MermaidDiagram> {
  MermaidImage? _shown;
  String? _error;
  Timer? _timer;
  var _asked = 0;
  var _hover = false;
  MermaidTheme? _theme;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = mermaidTheme(TickifyTheme.of(context));
    if (theme != _theme) {
      _theme = theme;
      _draw(now: true);
    }
  }

  @override
  void didUpdateWidget(MermaidDiagram old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code) _draw();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _draw({bool now = false}) {
    _timer?.cancel();
    if (drawnDiagram(widget.code, _theme!) case final hit?) return _show(hit);
    if (now || widget.debounce == Duration.zero) {
      unawaited(_ask());
    } else {
      _timer = Timer(widget.debounce, () => unawaited(_ask()));
    }
  }

  Future<void> _ask() async {
    final asked = ++_asked;
    final drawn = await drawDiagram(widget.code, _theme!);
    if (!mounted || asked != _asked) return; // a newer version was asked for meanwhile
    _show(drawn);
  }

  void _show(MermaidImage drawn) {
    if (!mounted) return;
    setState(() {
      if (drawn.png != null) {
        _shown = drawn;
        _error = null;
      } else {
        _error = drawn.error; // the last good drawing stays above the message
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final shown = _shown;
    final expand = ShellCommands.of(context)?.showMermaidDiagram;
    return Padding(
      padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (shown != null || _error == null)
            MouseRegion(
              onEnter: (_) => setState(() => _hover = true),
              onExit: (_) => setState(() => _hover = false),
              child: MermaidDiagramCanvas(
                padding: const EdgeInsets.all(ThemeTokens.s5),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Center(
                      child: shown != null
                          ? FittedBox(
                              key: const ValueKey('mermaid-image'),
                              fit: BoxFit.scaleDown,
                              child: Image.memory(
                                shown.png!,
                                width: shown.width,
                                height: shown.height,
                                gaplessPlayback: true,
                                filterQuality: FilterQuality.medium,
                              ),
                            )
                          : SizedBox(
                              height: 48,
                              child: Center(child: Text('Drawing the diagram…', style: t.dim)),
                            ),
                    ),
                    if (shown != null && expand != null)
                      Positioned(
                        top: -ThemeTokens.s3,
                        right: -ThemeTokens.s3,
                        child: MermaidDiagramButton(
                          key: const ValueKey('mermaid-expand'),
                          glyph: '⤢',
                          tooltip: 'Open full screen',
                          visible: _hover,
                          onTap: () => expand(widget.code),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          if (_error case final error?)
            Container(
              key: const ValueKey('mermaid-error'),
              margin: const EdgeInsets.only(top: ThemeTokens.s2),
              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
              decoration: BoxDecoration(
                color: t.danger.withValues(alpha: .08),
                border: Border.all(color: t.danger.withValues(alpha: .35)),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
              ),
              child: Text(
                'Diagram: ${error.split('\n').where((l) => l.trim().isNotEmpty).take(3).join(' ')}',
                style: t.small.copyWith(color: t.danger),
              ),
            ),
        ],
      ),
    );
  }
}

/// The surface a diagram sits on: a card one step above the page with a faint dot grid, like a whiteboard.
class MermaidDiagramCanvas extends StatelessWidget {
  /// Creates the canvas.
  const MermaidDiagramCanvas({super.key, required this.child, this.padding = EdgeInsets.zero, this.radius});

  /// What is on it.
  final Widget child;

  /// Room around [child].
  final EdgeInsets padding;

  /// Its corner radius (the large one by default).
  final double? radius;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final r = BorderRadius.circular(radius ?? ThemeTokens.radiusLg);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: mermaidCanvas(t),
        border: Border.all(color: t.border),
        borderRadius: r,
      ),
      child: ClipRRect(
        borderRadius: r,
        child: CustomPaint(
          painter: _DotGrid(t.text.withValues(alpha: t.brightness == Brightness.dark ? .07 : .09)),
          child: Padding(padding: padding, child: child),
        ),
      ),
    );
  }
}

class _DotGrid extends CustomPainter {
  _DotGrid(this.color);
  final Color color;
  static const _step = 16.0;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (var y = _step / 2; y < size.height; y += _step) {
      for (var x = _step / 2; x < size.width; x += _step) {
        canvas.drawCircle(Offset(x, y), .9, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DotGrid old) => old.color != color;
}

/// A small square button on a diagram ([glyph], [tooltip] for screen readers), drawn while [visible].
class MermaidDiagramButton extends StatefulWidget {
  /// Creates the button.
  const MermaidDiagramButton({
    super.key,
    required this.glyph,
    required this.tooltip,
    required this.onTap,
    this.visible = true,
    this.label,
  });

  /// What it shows.
  final String glyph;

  /// What it does, for screen readers.
  final String tooltip;

  /// Text after the glyph, if any.
  final String? label;

  /// Does it.
  final VoidCallback onTap;

  /// Whether it is drawn (it can still be clicked).
  final bool visible;

  @override
  State<MermaidDiagramButton> createState() => _MermaidDiagramButtonState();
}

class _MermaidDiagramButtonState extends State<MermaidDiagramButton> {
  var _hover = false;

  bool get _wide => widget.label != null || widget.glyph.length > 1;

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
          label: widget.tooltip,
          button: true,
          child: AnimatedOpacity(
            duration: ThemeTokens.quick,
            opacity: widget.visible || _hover ? 1 : 0,
            child: AnimatedContainer(
              duration: ThemeTokens.quick,
              height: 28,
              constraints: const BoxConstraints(minWidth: 28),
              padding: EdgeInsets.symmetric(horizontal: _wide ? ThemeTokens.s3 : 0),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: _hover ? Color.alphaBlend(t.hover, t.surface) : t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
                boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 3, offset: Offset(0, 1))],
              ),
              child: Text(
                widget.label == null ? widget.glyph : '${widget.glyph}  ${widget.label}',
                style: t.body.copyWith(color: _hover ? t.text : t.textDim, fontSize: _wide ? 12 : 14),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

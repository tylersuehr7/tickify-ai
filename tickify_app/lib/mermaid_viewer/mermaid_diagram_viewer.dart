import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../data/platform.dart';
import 'mermaid_diagram.dart';
import 'mermaid_style.dart';

/// How many times as many pixels the full-screen drawing has, so it stays sharp zoomed in.
const _sharpScale = 4.0;

/// The zoom range, as a share of the diagram's own size.
const minZoom = .1, maxZoom = 8.0;

/// A diagram full screen, to look closely: scroll or pinch to zoom, drag to move; +, − and 0 (fit) from the keyboard
/// or the toolbar. Esc closes it (the shell's key).
class MermaidDiagramViewer extends StatefulWidget {
  /// Shows [code].
  const MermaidDiagramViewer({super.key, required this.code, required this.onClose});

  /// The diagram's Mermaid source.
  final String code;

  /// Closes it.
  final VoidCallback onClose;

  @override
  State<MermaidDiagramViewer> createState() => _MermaidDiagramViewerState();
}

class _MermaidDiagramViewerState extends State<MermaidDiagramViewer> with SingleTickerProviderStateMixin {
  final _focus = FocusNode(debugLabel: 'diagram-viewer');
  final _transform = TransformationController();
  late final _motion = AnimationController(vsync: this, duration: const Duration(milliseconds: 180));
  Animation<Matrix4>? _tween;
  Matrix4? _target; // where the running animation ends
  MermaidImage? _image;
  String? _error;
  MermaidTheme? _theme;
  Size? _viewport;
  var _fitted = false;

  @override
  void initState() {
    super.initState();
    _transform.addListener(_changed);
    _motion.addListener(() {
      if (_tween case final tween?) _transform.value = tween.value;
    });
    // The shell holds focus; take it, for the zoom keys.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = mermaidTheme(TickifyTheme.of(context));
    if (theme == _theme) return;
    _theme = theme;
    // The card's drawing first (already drawn), then a sharper one to zoom into.
    _image = drawnDiagram(widget.code, theme, scale: _sharpScale) ?? drawnDiagram(widget.code, theme) ?? _image;
    unawaited(_drawSharp(theme));
  }

  Future<void> _drawSharp(MermaidTheme theme) async {
    final drawn = await drawDiagram(widget.code, theme, scale: _sharpScale);
    if (!mounted || theme != _theme) return;
    setState(() {
      if (drawn.png != null) {
        _image = drawn;
      } else if (_image == null) {
        _error = drawn.error;
      }
    });
    _fitOnce();
  }

  @override
  void dispose() {
    _transform.removeListener(_changed);
    _transform.dispose();
    _motion.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _changed() => setState(() {});

  /// How far in it is zoomed. InteractiveViewer reads (and limits) the scale as the largest of the three axes and
  /// zooms all three, so every transform here scales all three alike too: scaling only x and y would leave z at 1,
  /// and the scale read back would stick at 100% below it.
  double get _zoom => _transform.value.getMaxScaleOnAxis();

  /// The transform that shows the whole diagram centered, no larger than three times its size.
  Matrix4? _fitMatrix() {
    final image = _image, view = _viewport;
    if (image == null || view == null || image.width <= 0 || image.height <= 0) return null;
    const pad = ThemeTokens.s6 * 2;
    final z = math
        .min((view.width - pad * 2) / image.width, (view.height - pad * 2) / image.height)
        .clamp(minZoom, 3.0);
    return Matrix4.identity()
      ..translateByDouble((view.width - image.width * z) / 2, (view.height - image.height * z) / 2, 0, 1)
      ..scaleByDouble(z, z, z, 1);
  }

  void _fitOnce() {
    if (_fitted) return;
    final m = _fitMatrix();
    if (m == null) return;
    _fitted = true;
    _transform.value = m;
  }

  /// Where the view is, or is heading if it is moving: quick + + steps from where the first one ends.
  double get _settledZoom => _settled.getMaxScaleOnAxis();

  Matrix4 get _settled => _motion.isAnimating && _target != null ? _target! : _transform.value;

  void _animateTo(Matrix4 to) {
    _target = to;
    _tween = Matrix4Tween(
      begin: _transform.value.clone(),
      end: to,
    ).chain(CurveTween(curve: Curves.easeOutCubic)).animate(_motion);
    unawaited(_motion.forward(from: 0));
  }

  void fit() {
    if (_fitMatrix() case final m?) _animateTo(m);
  }

  /// Zooms to [zoom] (clamped) around the middle of the view.
  void zoomTo(double zoom) {
    final view = _viewport;
    if (view == null) return;
    final from = _settled;
    final z = zoom.clamp(minZoom, maxZoom), by = z / from.getMaxScaleOnAxis();
    final c = view.center(Offset.zero);
    _animateTo(
      Matrix4.identity()
        ..translateByDouble(c.dx, c.dy, 0, 1)
        ..scaleByDouble(by, by, by, 1)
        ..translateByDouble(-c.dx, -c.dy, 0, 1)
        ..multiply(from),
    );
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.equal || k == LogicalKeyboardKey.add || k == LogicalKeyboardKey.numpadAdd) {
      zoomTo(_settledZoom * 1.25);
    } else if (k == LogicalKeyboardKey.minus || k == LogicalKeyboardKey.numpadSubtract) {
      zoomTo(_settledZoom / 1.25);
    } else if (k == LogicalKeyboardKey.digit0 || k == LogicalKeyboardKey.numpad0) {
      fit();
    } else if (k == LogicalKeyboardKey.digit1 || k == LogicalKeyboardKey.numpad1) {
      zoomTo(1);
    } else {
      return KeyEventResult.ignored; // Esc and the rest: the shell's
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final image = _image;
    return Focus(
      focusNode: _focus,
      onKeyEvent: _onKey,
      child: Stack(
        key: const ValueKey('diagram-viewer'),
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: widget.onClose,
              child: ColoredBox(color: t.chrome.withValues(alpha: .72)),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.all(ThemeTokens.s6),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
                  boxShadow: ThemeTokens.popoverShadow,
                ),
                child: MermaidDiagramCanvas(
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final view = box.biggest;
                      if (view != _viewport) {
                        _viewport = view;
                        if (!_fitted) WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _fitOnce() : null);
                      }
                      return Stack(
                        children: [
                          Positioned.fill(
                            child: image?.png == null
                                ? Center(child: Text(_error ?? 'Drawing the diagram…', style: t.dim))
                                : InteractiveViewer(
                                    key: const ValueKey('diagram-zoom'),
                                    transformationController: _transform,
                                    constrained: false,
                                    boundaryMargin: const EdgeInsets.all(double.infinity),
                                    minScale: minZoom,
                                    maxScale: maxZoom,
                                    onInteractionStart: (_) => _motion.stop(),
                                    child: Opacity(
                                      opacity: _fitted ? 1 : 0, // nothing at the wrong size before the first fit
                                      child: Image.memory(
                                        image!.png!,
                                        key: const ValueKey('diagram-full-image'),
                                        width: image.width,
                                        height: image.height,
                                        gaplessPlayback: true,
                                        filterQuality: FilterQuality.medium,
                                      ),
                                    ),
                                  ),
                          ),
                          Positioned(top: ThemeTokens.s4, right: ThemeTokens.s4, child: _toolbar(t)),
                          Positioned(
                            left: ThemeTokens.s5,
                            bottom: ThemeTokens.s4,
                            child: IgnorePointer(
                              child: Text(
                                'Scroll or pinch to zoom · drag to move · 0 to fit · Esc to close',
                                style: t.small.copyWith(color: t.textFaint),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar(ThemeTokens t) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      MermaidDiagramButton(
        key: const ValueKey('diagram-zoom-out'),
        glyph: '−',
        tooltip: 'Zoom out',
        onTap: () => zoomTo(_settledZoom / 1.25),
      ),
      const SizedBox(width: ThemeTokens.s2),
      MermaidDiagramButton(
        key: const ValueKey('diagram-zoom-reset'),
        glyph: '${(_zoom * 100).round()}%',
        tooltip: 'Actual size',
        onTap: () => zoomTo(1),
      ),
      const SizedBox(width: ThemeTokens.s2),
      MermaidDiagramButton(
        key: const ValueKey('diagram-zoom-in'),
        glyph: '+',
        tooltip: 'Zoom in',
        onTap: () => zoomTo(_settledZoom * 1.25),
      ),
      const SizedBox(width: ThemeTokens.s3),
      MermaidDiagramButton(
        key: const ValueKey('diagram-fit'),
        glyph: '⤡',
        label: 'Fit',
        tooltip: 'Fit to screen',
        onTap: fit,
      ),
      const SizedBox(width: ThemeTokens.s3),
      MermaidDiagramButton(key: const ValueKey('diagram-close'), glyph: '×', tooltip: 'Close', onTap: widget.onClose),
    ],
  );
}

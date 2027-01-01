import 'dart:async';

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// Says what [child] is when the pointer rests on it: a small label below it (above, when there is no room), its
/// left edge on the control's. For controls that are a glyph alone, away from the window's right edge (the label
/// is not moved sideways to fit). Where there is no overlay to draw on, [child] is shown as it is.
class TTooltip extends StatefulWidget {
  /// Creates the tooltip.
  const TTooltip({super.key, required this.message, required this.child, this.shortcut});

  /// What it says.
  final String message;

  /// A shortcut shown after the message, dimmer.
  final String? shortcut;

  /// What it is about.
  final Widget child;

  @override
  State<TTooltip> createState() => _TTooltipState();
}

class _TTooltipState extends State<TTooltip> {
  final _portal = OverlayPortalController();
  final _link = LayerLink();
  Timer? _wait;

  /// How long the pointer rests before the label shows.
  static const _delay = Duration(milliseconds: 450);

  void _enter() {
    _wait?.cancel();
    _wait = Timer(_delay, () {
      if (mounted) _portal.show();
    });
  }

  void _leave() {
    _wait?.cancel();
    if (_portal.isShowing) _portal.hide();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (Overlay.maybeOf(context) == null) return widget.child;
    final t = TickifyTheme.of(context);
    return MouseRegion(
      onEnter: (_) => _enter(),
      onExit: (_) => _leave(),
      child: Listener(
        // A click is an answer: the label goes.
        onPointerDown: (_) => _leave(),
        child: CompositedTransformTarget(
          link: _link,
          child: OverlayPortal(
            controller: _portal,
            overlayChildBuilder: (context) {
              // Below the control, its left edge on the control's; above it when the window has no room below. It is
              // not moved sideways: a control near the window's right edge would need that first.
              final box = this.context.findRenderObject() as RenderBox?;
              final screen = MediaQuery.sizeOf(context);
              final origin = box == null || !box.attached ? Offset.zero : box.localToGlobal(Offset.zero);
              final below = origin.dy + (box?.size.height ?? 0) + 6 + 28 < screen.height;
              return Positioned(
                left: 0,
                top: 0,
                child: CompositedTransformFollower(
                  link: _link,
                  showWhenUnlinked: false,
                  targetAnchor: below ? Alignment.bottomLeft : Alignment.topLeft,
                  followerAnchor: below ? Alignment.topLeft : Alignment.bottomLeft,
                  offset: Offset(0, below ? 6 : -6),
                  child: IgnorePointer(
                    child: Container(
                      key: const ValueKey('tooltip'),
                      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2 + 1),
                      decoration: BoxDecoration(
                        color: t.raised,
                        border: Border.all(color: t.border),
                        borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
                        boxShadow: ThemeTokens.popoverShadow,
                      ),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: widget.message),
                            if (widget.shortcut != null)
                              TextSpan(
                                text: '  ${widget.shortcut}',
                                style: TextStyle(color: t.textFaint),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        style: t.small.copyWith(color: t.text),
                      ),
                    ),
                  ),
                ),
              );
            },
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

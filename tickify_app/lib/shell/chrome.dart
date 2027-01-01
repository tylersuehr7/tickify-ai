import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../common/widgets.dart';

/// The buttons beside the window's own, over the top of the sidebar: the one that folds the sidebar away, Back,
/// Forward and search. They stay where they are when the sidebar is folded; the canvas then starts below them, and
/// otherwise runs to the top of the window.
class Toolbar extends StatelessWidget {
  /// Creates the buttons.
  const Toolbar({
    super.key,
    required this.sidebarCollapsed,
    required this.onToggleSidebar,
    required this.canBack,
    required this.canForward,
    required this.onBack,
    required this.onForward,
    required this.onSearch,
  });

  /// Whether the sidebar is folded away now.
  final bool sidebarCollapsed;

  /// Folds the sidebar, or brings it back.
  final VoidCallback onToggleSidebar;

  /// Whether the back arrow does anything.
  final bool canBack;

  /// Whether the forward arrow does anything.
  final bool canForward;

  /// Goes back.
  final VoidCallback onBack;

  /// Goes forward.
  final VoidCallback onForward;

  /// Opens the palette.
  final VoidCallback onSearch;

  /// A button's width and height.
  static const double button = 28;

  /// How wide the row is: from the window's buttons to where the sidebar's tiles end, the buttons spread evenly
  /// along it, so the strip is as far from the sidebar's right edge as the window's buttons are from its left.
  static const double width = ThemeTokens.sidebarWidth - ThemeTokens.s3 - ThemeTokens.windowButtons;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      key: const ValueKey('toolbar'),
      width: width,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          _BarButton(
            key: const ValueKey('sidebar-toggle'),
            label: sidebarCollapsed ? 'Show sidebar' : 'Hide sidebar',
            shortcut: '⌘\\',
            onTap: onToggleSidebar,
            glyph: const Size(16, 14),
            painter: (color) => _SidebarGlyph(color, open: !sidebarCollapsed),
          ),
          _BarButton(
            key: const ValueKey('nav-back'),
            label: 'Back',
            shortcut: '⌘[',
            onTap: canBack ? onBack : null,
            painter: (color) => ChevronPainter(color, left: true),
          ),
          _BarButton(
            key: const ValueKey('nav-forward'),
            label: 'Forward',
            shortcut: '⌘]',
            onTap: canForward ? onForward : null,
            painter: (color) => ChevronPainter(color, left: false),
          ),
          // Search issues, projects and documents, go anywhere, make things: the command palette.
          _BarButton(
            key: const ValueKey('search-button'),
            label: 'Search or run a command',
            shortcut: '⌘K',
            onTap: onSearch,
            glyph: const Size.square(15),
            painter: _SearchGlyph.new,
          ),
        ],
      ),
    );
  }
}

/// How long the sidebar takes to fold away or come back.
const sidebarMotion = Duration(milliseconds: 220);

/// One of the toolbar's buttons: a glyph that says what it is when the pointer rests on it; dimmed, and not a
/// button, without [onTap].
class _BarButton extends StatefulWidget {
  const _BarButton({
    super.key,
    required this.label,
    required this.shortcut,
    required this.onTap,
    required this.painter,
    this.glyph = const Size.square(16),
  });
  final String label;
  final String shortcut;
  final VoidCallback? onTap;
  final Size glyph;
  final CustomPainter Function(Color color) painter;

  @override
  State<_BarButton> createState() => _BarButtonState();
}

class _BarButtonState extends State<_BarButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    final color = !enabled ? t.textFaint.withValues(alpha: .45) : (_hover ? t.text : t.textDim);
    return TTooltip(
      message: widget.label,
      shortcut: widget.shortcut,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Semantics(
            button: true,
            enabled: enabled,
            label: widget.label,
            child: AnimatedContainer(
              duration: ThemeTokens.quick,
              width: Toolbar.button,
              height: Toolbar.button,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: enabled && _hover ? t.hover : const Color(0x00000000),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
              ),
              child: CustomPaint(size: widget.glyph, painter: widget.painter(color)),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchGlyph extends CustomPainter {
  _SearchGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(w * .44, w * .44), w * .3, p);
    canvas.drawLine(Offset(w * .67, w * .67), Offset(w - 1.5, w - 1.5), p);
  }

  @override
  bool shouldRepaint(_SearchGlyph old) => old.color != color;
}

/// A window with its sidebar: a rounded frame and the line where the sidebar ends; the sidebar is filled in while
/// it is shown.
class _SidebarGlyph extends CustomPainter {
  _SidebarGlyph(this.color, {required this.open});
  final Color color;
  final bool open;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeJoin = StrokeJoin.round;
    final frame = RRect.fromRectAndRadius(
      Rect.fromLTWH(.65, .65, size.width - 1.3, size.height - 1.3),
      const Radius.circular(3.2),
    );
    final divider = size.width * .36;
    if (open) {
      canvas.save();
      canvas.clipRRect(frame);
      canvas.drawRect(Rect.fromLTWH(0, 0, divider, size.height), Paint()..color = color.withValues(alpha: .28));
      canvas.restore();
    }
    canvas.drawRRect(frame, stroke);
    canvas.drawLine(Offset(divider, 1), Offset(divider, size.height - 1), stroke);
  }

  @override
  bool shouldRepaint(_SidebarGlyph old) => old.color != color || old.open != open;
}

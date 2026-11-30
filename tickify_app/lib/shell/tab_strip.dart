import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../common/theme.dart';

/// The window's tabs (TIC-001), across the top of the canvas while there are two or more: each a page kept open, by
/// its name. A click shows one; its × (or a middle click) closes it; + opens another on the page shown.
class TabStrip extends StatelessWidget {
  /// Creates the strip.
  const TabStrip({
    super.key,
    required this.titles,
    required this.ids,
    required this.active,
    required this.onSelect,
    required this.onClose,
    required this.onNew,
  });

  /// Each tab's name, in order.
  final List<String> titles;

  /// What each tab is (it stays the same when others close), for keys.
  final List<int> ids;

  /// The tab shown.
  final int active;

  /// A tab was clicked.
  final ValueChanged<int> onSelect;

  /// A tab's × was clicked.
  final ValueChanged<int> onClose;

  /// + was clicked.
  final VoidCallback onNew;

  @override
  Widget build(BuildContext context) => Padding(
    key: const ValueKey('tab-strip'),
    padding: const EdgeInsets.fromLTRB(ThemeTokens.s4, ThemeTokens.s3, ThemeTokens.s4, 0),
    child: Row(
      children: [
        for (final (k, title) in titles.indexed) ...[
          if (k > 0) const SizedBox(width: ThemeTokens.s1),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 220),
              child: _Tab(
                key: ValueKey('window-tab-${ids[k]}'),
                title: title,
                index: k,
                selected: k == active,
                onSelect: () => onSelect(k),
                onClose: () => onClose(k),
              ),
            ),
          ),
        ],
        const SizedBox(width: ThemeTokens.s2),
        _StripButton(key: const ValueKey('window-tab-new'), plus: true, onTap: onNew),
      ],
    ),
  );
}

class _Tab extends StatefulWidget {
  const _Tab({
    super.key,
    required this.title,
    required this.index,
    required this.selected,
    required this.onSelect,
    required this.onClose,
  });
  final String title;
  final int index;
  final bool selected;
  final VoidCallback onSelect, onClose;

  @override
  State<_Tab> createState() => _TabState();
}

class _TabState extends State<_Tab> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final on = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Listener(
        // A middle click closes the tab, as in a browser.
        onPointerDown: (e) {
          if (e.buttons & kMiddleMouseButton != 0) widget.onClose();
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onSelect,
          child: AnimatedContainer(
            duration: ThemeTokens.quick,
            height: 30,
            padding: const EdgeInsets.only(left: ThemeTokens.s4, right: ThemeTokens.s2),
            decoration: BoxDecoration(
              color: on ? Color.alphaBlend(t.hover, t.raised) : (_hover ? t.hover : const Color(0x00000000)),
              border: Border.all(color: on ? t.border : const Color(0x00000000)),
              borderRadius: BorderRadius.circular(ThemeTokens.radius),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: t.body.copyWith(
                      color: on ? t.text : t.textDim,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                const SizedBox(width: ThemeTokens.s2),
                // The × shows on the tab in view and under the pointer; its room is kept, so names don't shift.
                Opacity(
                  opacity: on || _hover ? 1 : 0,
                  child: _StripButton(
                    key: ValueKey('window-tab-close-${widget.index}'),
                    plus: false,
                    onTap: widget.onClose,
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

/// A small square button of the strip: + (a new tab) or × (close this one).
class _StripButton extends StatefulWidget {
  const _StripButton({super.key, required this.plus, required this.onTap});
  final bool plus;
  final VoidCallback onTap;

  @override
  State<_StripButton> createState() => _StripButtonState();
}

class _StripButtonState extends State<_StripButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final size = widget.plus ? 28.0 : 18.0;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(widget.plus ? ThemeTokens.radius : 5),
          ),
          child: Center(
            child: SizedBox.square(
              dimension: widget.plus ? 12 : 8,
              child: CustomPaint(painter: _MarkPainter(_hover ? t.text : t.textDim, plus: widget.plus)),
            ),
          ),
        ),
      ),
    );
  }
}

class _MarkPainter extends CustomPainter {
  _MarkPainter(this.color, {required this.plus});
  final Color color;
  final bool plus;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    final w = size.width, h = size.height;
    if (plus) {
      canvas
        ..drawLine(Offset(w / 2, 0), Offset(w / 2, h), p)
        ..drawLine(Offset(0, h / 2), Offset(w, h / 2), p);
    } else {
      canvas
        ..drawLine(Offset.zero, Offset(w, h), p)
        ..drawLine(Offset(w, 0), Offset(0, h), p);
    }
  }

  @override
  bool shouldRepaint(_MarkPainter old) => old.color != color || old.plus != plus;
}

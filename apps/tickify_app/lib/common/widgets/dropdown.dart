/// A dropdown menu, and the chevron it shows.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'buttons.dart';
import 'text.dart';

/// A pill that opens a menu below it: the options, the current one checked. A click outside or Esc closes it.
class TDropdown<T> extends StatefulWidget {
  /// Creates the dropdown.
  const TDropdown({super.key, required this.label, required this.options, required this.value, required this.onSelect});

  /// What it chooses ("Group").
  final String label;

  /// The options and their names.
  final List<(T, String)> options;

  /// The current option.
  final T value;

  /// An option was chosen.
  final ValueChanged<T> onSelect;

  @override
  State<TDropdown<T>> createState() => _TDropdownState<T>();
}

class _TDropdownState<T> extends State<TDropdown<T>> {
  final _menu = OverlayPortalController();
  final _link = LayerLink();
  final _focus = FocusNode(debugLabel: 'dropdown');

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _toggle() {
    if (_menu.isShowing) {
      _menu.hide();
    } else {
      _menu.show();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
    setState(() {});
  }

  void _close() {
    _menu.hide();
    _focus.unfocus();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final current = widget.options.where((o) => o.$1 == widget.value).firstOrNull?.$2 ?? '${widget.value}';
    return CompositedTransformTarget(
      link: _link,
      child: OverlayPortal(
        controller: _menu,
        overlayChildBuilder: (context) => Stack(
          children: [
            Positioned.fill(
              child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _close),
            ),
            CompositedTransformFollower(
              link: _link,
              targetAnchor: Alignment.bottomLeft,
              offset: const Offset(0, 6),
              child: Align(
                alignment: Alignment.topLeft,
                child: Focus(
                  focusNode: _focus,
                  onKeyEvent: (node, e) {
                    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                      _close();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: Container(
                    key: ValueKey('menu-${widget.label}'),
                    width: 200,
                    padding: const EdgeInsets.all(ThemeTokens.s2),
                    decoration: BoxDecoration(
                      color: t.surface,
                      border: Border.all(color: t.border),
                      borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
                      boxShadow: ThemeTokens.popoverShadow,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            ThemeTokens.s3,
                            ThemeTokens.s2,
                            ThemeTokens.s3,
                            ThemeTokens.s2,
                          ),
                          child: Text(widget.label, style: t.small.copyWith(color: t.textFaint)),
                        ),
                        for (final (value, name) in widget.options)
                          _MenuItem(
                            key: ValueKey('option-$name'),
                            label: name,
                            checked: value == widget.value,
                            onTap: () {
                              _close();
                              widget.onSelect(value);
                            },
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        child: TFilterChip(label: '${widget.label}: $current', active: false, chevron: true, onTap: _toggle),
      ),
    );
  }
}

class _MenuItem extends StatefulWidget {
  const _MenuItem({super.key, required this.label, required this.checked, required this.onTap});
  final String label;
  final bool checked;
  final VoidCallback onTap;

  @override
  State<_MenuItem> createState() => _MenuItemState();
}

class _MenuItemState extends State<_MenuItem> {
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
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: _hover ? t.hover : const Color(0x00000000),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: Row(
            children: [
              Expanded(child: TText(widget.label, color: widget.checked ? t.text : t.textDim)),
              if (widget.checked)
                Text(
                  '✓',
                  style: t.body.copyWith(color: t.accent, fontWeight: FontWeight.w600),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A small down chevron (a chooser opens below), drawn so it sits centered beside text.
class TChevronDown extends StatelessWidget {
  /// Creates the chevron.
  const TChevronDown({super.key, required this.color, this.size = 10});

  /// Stroke color.
  final Color color;

  /// Box size.
  final double size;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(painter: _ChevronDownPainter(color)),
  );
}

class _ChevronDownPainter extends CustomPainter {
  _ChevronDownPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    canvas.drawPath(
      Path()
        ..moveTo(w * .18, w * .36)
        ..lineTo(w * .5, w * .66)
        ..lineTo(w * .82, w * .36),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_ChevronDownPainter old) => old.color != color;
}

// A block on screen: the gutter to its left (fold a heading, drag or select the block), the selection highlight, and
// where dragged blocks can be dropped.
part of 'document_editor.dart';

/// How wide the gutter left of the blocks is: the editor's left padding, so the text lines up with the page around it.
const _gutter = ThemeTokens.s6;

/// One block on screen, with its gutter. Dropping dragged blocks on its top half puts them before it, on its
/// bottom half after it.
class _BlockRow extends StatefulWidget {
  const _BlockRow({super.key, required this.vm, required this.index, required this.position, required this.child});
  final DocumentEditorViewModel vm;

  /// The block's index in the document.
  final int index;

  /// Its place among the blocks on screen.
  final int position;

  final Widget child;

  @override
  State<_BlockRow> createState() => _BlockRowState();
}

class _BlockRowState extends State<_BlockRow> {
  var _hover = false;

  /// While blocks are dragged over this one: whether they would go above it (null: nothing dragged over).
  bool? _dropAbove;

  bool _above(Offset global) {
    final box = context.findRenderObject() as RenderBox;
    return box.globalToLocal(global).dy < box.size.height / 2;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final vm = widget.vm, i = widget.index;
    final s = vm.selected;
    final isSelected = s != null && i >= s.start && i <= s.end;
    final editing = vm.active == i;
    final canFold = vm.canFold(i), folded = vm.isFolded(i);
    final heading = vm.headingLevel(i);
    final range = isSelected ? s : (start: i, end: i);
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: _gutter,
          child: Padding(
            padding: EdgeInsets.only(
              top: heading == null ? 3 : (heading <= 2 ? ThemeTokens.s5 + 4 : ThemeTokens.s4 + 3),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (canFold && !editing)
                  _GutterButton(
                    key: ValueKey('fold-$i'),
                    visible: _hover || folded,
                    tooltip: folded ? 'Unfold' : 'Fold',
                    onTap: () => vm.toggleFold(i),
                    child: RotatedBox(
                      quarterTurns: folded ? 0 : 1,
                      child: CustomPaint(painter: ChevronPainter(t.textFaint, left: false)),
                    ),
                  ),
                if (vm.writable && !editing)
                  Draggable<BlockRange>(
                    data: range,
                    dragAnchorStrategy: pointerDragAnchorStrategy,
                    feedback: _DragFeedback(
                      text: vm.doc.blocks[range.start].text,
                      count: range.end - range.start + 1,
                      t: t,
                    ),
                    child: _GutterButton(
                      key: ValueKey('grip-$i'),
                      visible: _hover || isSelected,
                      tooltip: 'Drag to move, click to select',
                      onTap: () => vm.selectBlock(i, extend: HardwareKeyboard.instance.isShiftPressed),
                      child: CustomPaint(painter: _GripPainter(t.textFaint)),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(
          child: DecoratedBox(
            key: isSelected ? ValueKey('selected-$i') : null,
            decoration: BoxDecoration(
              color: isSelected ? t.accent.withValues(alpha: .13) : null,
              borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
            ),
            child: folded
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(child: widget.child),
                      Padding(
                        padding: EdgeInsets.only(left: ThemeTokens.s3, top: heading != null && heading <= 2 ? 22 : 16),
                        child: Text('…', style: t.dim),
                      ),
                    ],
                  )
                : widget.child,
          ),
        ),
        // The right gutter: copy the block (its Markdown), shown under the pointer, read-only workspaces too.
        SizedBox(
          width: _gutter,
          child: Padding(
            padding: EdgeInsets.only(
              top: heading == null
                  ? 3
                  : (heading <= 2 ? ThemeTokens.s5 + 4 : ThemeTokens.s4 + 3), // level with the grip
            ),
            child: Align(
              alignment: Alignment.topRight,
              child: _CopyBlockButton(
                key: ValueKey('copy-block-$i'),
                visible: _hover && !editing,
                onCopy: () => vm.copyBlock(i),
              ),
            ),
          ),
        ),
      ],
    );
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: DragTarget<BlockRange>(
        onWillAcceptWithDetails: (d) => vm.writable,
        onMove: (d) {
          final above = _above(d.offset);
          if (above != _dropAbove) setState(() => _dropAbove = above);
        },
        onLeave: (_) => setState(() => _dropAbove = null),
        onAcceptWithDetails: (d) {
          final above = _above(d.offset);
          setState(() => _dropAbove = null);
          vm.moveBlocks(d.data, above ? widget.position : widget.position + 1);
        },
        builder: (context, _, _) => Stack(
          clipBehavior: Clip.none,
          fit: StackFit.passthrough,
          children: [
            row,
            if (_dropAbove != null)
              Positioned(
                left: _gutter,
                right: _gutter,
                top: _dropAbove! ? -2 : null,
                bottom: _dropAbove! ? null : 2,
                child: _DropLine(color: t.accent),
              ),
          ],
        ),
      ),
    );
  }
}

/// Below the last block: blocks dropped here go to the end.
class _DropTail extends StatefulWidget {
  const _DropTail({required this.vm, required this.position, required this.child});
  final DocumentEditorViewModel vm;
  final int position;
  final Widget child;

  @override
  State<_DropTail> createState() => _DropTailState();
}

class _DropTailState extends State<_DropTail> {
  var _over = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return DragTarget<BlockRange>(
      onWillAcceptWithDetails: (_) => widget.vm.writable,
      onMove: (_) {
        if (!_over) setState(() => _over = true);
      },
      onLeave: (_) => setState(() => _over = false),
      onAcceptWithDetails: (d) {
        setState(() => _over = false);
        widget.vm.moveBlocks(d.data, widget.position);
      },
      builder: (context, _, _) => Stack(
        fit: StackFit.passthrough,
        children: [
          widget.child,
          if (_over)
            Positioned(
              left: _gutter,
              right: _gutter,
              top: 0,
              child: _DropLine(color: t.accent),
            ),
        ],
      ),
    );
  }
}

class _DropLine extends StatelessWidget {
  const _DropLine({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    height: 3,
    decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2)),
  );
}

/// A small square button in the gutter, drawn only while [visible] (it still takes its space).
class _GutterButton extends StatefulWidget {
  const _GutterButton({
    super.key,
    required this.visible,
    required this.onTap,
    required this.tooltip,
    required this.child,
  });
  final bool visible;
  final VoidCallback onTap;
  final String tooltip;
  final Widget child;

  @override
  State<_GutterButton> createState() => _GutterButtonState();
}

class _GutterButtonState extends State<_GutterButton> {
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
          label: widget.tooltip,
          button: true,
          child: AnimatedOpacity(
            duration: ThemeTokens.quick,
            opacity: widget.visible ? 1 : 0,
            child: Container(
              width: 12,
              height: 20,
              padding: const EdgeInsets.symmetric(horizontal: 1, vertical: 4),
              decoration: BoxDecoration(color: _hover ? t.hover : null, borderRadius: BorderRadius.circular(4)),
              child: widget.child,
            ),
          ),
        ),
      ),
    );
  }
}

/// What follows the pointer while blocks are dragged: the first line of the first one, and how many there are.
class _DragFeedback extends StatelessWidget {
  const _DragFeedback({required this.text, required this.count, required this.t});
  final String text;
  final int count;
  final ThemeTokens t;

  @override
  Widget build(BuildContext context) {
    final first = text
        .split('\n')
        .first
        .replaceFirst(RegExp(r'^(#{1,6}\s+|[-*+]\s+(\[[ xX]\]\s)?|\d+[.)]\s+|>\s?)'), '');
    return Transform.translate(
      offset: const Offset(12, -14),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 320),
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
        decoration: BoxDecoration(
          color: t.surface.withValues(alpha: .96),
          border: Border.all(color: t.accent.withValues(alpha: .5)),
          borderRadius: BorderRadius.circular(ThemeTokens.radius),
          boxShadow: ThemeTokens.popoverShadow,
        ),
        child: Text(
          count == 1 ? first : '$first  +${count - 1} more',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.small.copyWith(color: t.text, decoration: TextDecoration.none),
        ),
      ),
    );
  }
}

/// Copies its block: two overlapping pages, which turn into a tick for a moment once copied.
class _CopyBlockButton extends StatefulWidget {
  const _CopyBlockButton({super.key, required this.visible, required this.onCopy});
  final bool visible;
  final Future<void> Function() onCopy;

  @override
  State<_CopyBlockButton> createState() => _CopyBlockButtonState();
}

class _CopyBlockButtonState extends State<_CopyBlockButton> {
  var _hover = false, _copied = false;
  Timer? _reset;

  Future<void> _copy() async {
    await widget.onCopy();
    if (!mounted) return;
    setState(() => _copied = true);
    _reset?.cancel();
    _reset = Timer(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  void dispose() {
    _reset?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final shown = widget.visible || _copied;
    return MouseRegion(
      cursor: shown ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: shown ? _copy : null,
        child: Semantics(
          label: _copied ? 'Copied' : 'Copy block',
          button: true,
          child: AnimatedOpacity(
            duration: ThemeTokens.quick,
            opacity: shown ? 1 : 0,
            child: Container(
              width: 20,
              height: 20,
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(color: _hover ? t.hover : null, borderRadius: BorderRadius.circular(4)),
              child: CustomPaint(
                painter: _CopyGlyphPainter(_copied ? t.success : (_hover ? t.textDim : t.textFaint), copied: _copied),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Two overlapping rounded pages (copy), or a tick (copied).
class _CopyGlyphPainter extends CustomPainter {
  _CopyGlyphPainter(this.color, {required this.copied});
  final Color color;
  final bool copied;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    if (copied) {
      canvas.drawPath(
        Path()
          ..moveTo(w * .15, w * .55)
          ..lineTo(w * .4, w * .8)
          ..lineTo(w * .88, w * .25),
        stroke,
      );
      return;
    }
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * .32, w * .32, w * .62, w * .62), const Radius.circular(2)),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(w * .2, w * .68)
        ..lineTo(w * .14, w * .68)
        ..arcToPoint(Offset(w * .06, w * .6), radius: const Radius.circular(2), clockwise: true)
        ..lineTo(w * .06, w * .14)
        ..arcToPoint(Offset(w * .14, w * .06), radius: const Radius.circular(2), clockwise: true)
        ..lineTo(w * .6, w * .06)
        ..arcToPoint(Offset(w * .68, w * .14), radius: const Radius.circular(2), clockwise: true)
        ..lineTo(w * .68, w * .2),
      stroke,
    );
  }

  @override
  bool shouldRepaint(_CopyGlyphPainter old) => old.color != color || old.copied != copied;
}

/// Six dots, two columns of three: a handle to drag by.
class _GripPainter extends CustomPainter {
  _GripPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    for (final x in [size.width * .3, size.width * .7]) {
      for (final y in [size.height * .2, size.height * .5, size.height * .8]) {
        canvas.drawCircle(Offset(x, y), 1.3, paint);
      }
    }
  }

  @override
  bool shouldRepaint(_GripPainter old) => old.color != color;
}

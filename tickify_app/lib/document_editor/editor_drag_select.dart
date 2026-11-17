// Selecting blocks by dragging across them.
part of 'document_editor.dart';

/// Press on a block and drag up or down: once the pointer crosses into another block, every block from the first to
/// the one under the pointer is selected (as Esc and ⇧↓ select them), following it as it moves, and the page scrolls
/// when it nears the top or bottom. Within one block nothing changes (a click still edits it, a link still opens, a
/// table's border still sizes its column); nor from the block being edited (dragging there selects its text), nor
/// from a gutter (the left one's handle moves blocks).
class _DragSelect extends StatefulWidget {
  const _DragSelect({required this.vm, required this.rowKeys, required this.scroll, required this.child});
  final DocumentEditorViewModel vm;
  final Map<int, GlobalKey> rowKeys;
  final ScrollController scroll;
  final Widget child;

  @override
  State<_DragSelect> createState() => _DragSelectState();
}

class _DragSelectState extends State<_DragSelect> {
  int? _from; // the block the press began on
  var _selecting = false;
  Offset _at = Offset.zero; // the pointer, in window coordinates
  Timer? _autoScroll;

  /// The block on screen at [global] (the nearest one above or below when between or past them), with whether the
  /// point is in its text column rather than a gutter. Null when no block is on screen.
  ({int index, bool inText})? _blockAt(Offset global) {
    ({int index, Rect rect})? best;
    for (final i in widget.vm.visible) {
      final box = widget.rowKeys[i]?.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) continue;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (best == null || global.dy >= rect.top) best = (index: i, rect: rect);
      if (global.dy < rect.bottom) break;
    }
    if (best == null) return null;
    final x = global.dx;
    return (index: best.index, inText: x >= best.rect.left + _gutter && x <= best.rect.right - _gutter);
  }

  void _down(PointerDownEvent e) {
    _from = null;
    _selecting = false;
    if (e.kind != PointerDeviceKind.mouse && e.kind != PointerDeviceKind.trackpad) return;
    if (e.buttons != kPrimaryButton || HardwareKeyboard.instance.isShiftPressed) return;
    final hit = _blockAt(e.position);
    if (hit == null || !hit.inText || hit.index == widget.vm.active) return;
    _from = hit.index;
  }

  void _move(PointerMoveEvent e) {
    final from = _from;
    if (from == null) return;
    _at = e.position;
    final hit = _blockAt(e.position);
    if (hit == null) return;
    if (!_selecting && hit.index == from) return; // still within the first block: its own gestures
    _selecting = true;
    _select(hit.index);
    _scrollNearEdges();
  }

  void _select(int to) {
    final vm = widget.vm, from = _from!;
    final s = vm.selected;
    final lo = from < to ? from : to, hi = from < to ? to : from;
    if (s != null && s.start == lo && s.end == hi) return;
    vm.selectBlock(from);
    if (to != from) vm.selectBlock(to, extend: true);
  }

  /// While the pointer is near the top or bottom of the page, scrolls toward it (faster the nearer), selecting on.
  void _scrollNearEdges() {
    _autoScroll ??= Timer.periodic(const Duration(milliseconds: 16), (_) {
      final scroll = widget.scroll;
      final view = scroll.hasClients ? scroll.position.context.notificationContext?.findRenderObject() : null;
      if (!_selecting || view is! RenderBox || !view.attached) return _stopScrolling();
      final top = view.localToGlobal(Offset.zero).dy, bottom = top + view.size.height;
      const edge = 48.0;
      final double step;
      if (_at.dy < top + edge) {
        step = -((top + edge - _at.dy) / edge).clamp(0.0, 1.0) * 18;
      } else if (_at.dy > bottom - edge) {
        step = ((_at.dy - (bottom - edge)) / edge).clamp(0.0, 1.0) * 18;
      } else {
        return;
      }
      final p = scroll.position;
      final to = (p.pixels + step).clamp(p.minScrollExtent, p.maxScrollExtent);
      if (to == p.pixels) return;
      scroll.jumpTo(to);
      final hit = _blockAt(_at);
      if (hit != null) _select(hit.index);
    });
  }

  void _stopScrolling() {
    _autoScroll?.cancel();
    _autoScroll = null;
  }

  void _up(PointerEvent _) {
    _from = null;
    _selecting = false;
    _stopScrolling();
  }

  @override
  void dispose() {
    _stopScrolling();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _down,
    onPointerMove: _move,
    onPointerUp: _up,
    onPointerCancel: _up,
    child: widget.child,
  );
}

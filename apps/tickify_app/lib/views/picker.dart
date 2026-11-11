import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import 'fuzzy.dart';

/// A choice in a [Picker].
class PickerItem {
  /// Creates an item.
  const PickerItem(this.id, this.label, {this.detail, this.leading, this.checked = false});

  /// Stable ID (for keys and tests).
  final String id;

  /// What it says (and what typing filters on).
  final String label;

  /// Dim text after the label.
  final String? detail;

  /// An icon before the label.
  final Widget? leading;

  /// Whether it is the current value (single) or selected (multi).
  final bool checked;
}

/// What a [Picker] edits (PRD ED-1): its items, rebuilt after every change, and what choosing does.
class PickerSpec {
  /// Creates a spec.
  const PickerSpec({
    required this.title,
    required this.items,
    this.choose,
    this.multi = false,
    this.freeText,
    this.placeholder = 'Type to filter',
  });

  /// Shown above the input ("Status · ORB-007").
  final String title;

  /// The items for the current state (called again after each change).
  final List<PickerItem> Function() items;

  /// Choosing an item. Single pickers close after it; multi pickers stay open (Esc closes).
  final void Function(PickerItem item)? choose;

  /// Toggles instead of picking one.
  final bool multi;

  /// Enter with typed text that matches no item: applies it. Returns an error to show instead, or null on success.
  final String? Function(String text)? freeText;

  /// The input's placeholder.
  final String placeholder;
}

/// A picker overlay: an input filtering a list. Up/Down move, Enter chooses, Esc or a click outside closes.
class Picker extends StatefulWidget {
  /// Creates the picker.
  const Picker({super.key, required this.spec, required this.onClose, this.refresh});

  /// What it edits.
  final PickerSpec spec;

  /// Closes it.
  final VoidCallback onClose;

  /// Rebuilds the items when it notifies (the workspace after an edit).
  final Listenable? refresh;

  @override
  State<Picker> createState() => _PickerState();
}

class _PickerState extends State<Picker> {
  final _text = TextEditingController();
  final _input = FocusNode(debugLabel: 'picker');
  final _scroll = ScrollController();
  var _sel = 0;
  String? _error;

  static const _row = 32.0;

  @override
  void initState() {
    super.initState();
    // A single picker starts on the current value.
    if (!widget.spec.multi) _sel = widget.spec.items().indexWhere((i) => i.checked).clamp(0, 1 << 20);
    widget.refresh?.addListener(_refresh);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _input.requestFocus();
    });
  }

  @override
  void dispose() {
    widget.refresh?.removeListener(_refresh);
    _text.dispose();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _refresh() {
    if (mounted) setState(() {});
  }

  List<PickerItem> _items() {
    final all = widget.spec.items();
    final q = _text.text.trim();
    if (q.isEmpty) return all;
    final scored = [
      for (final (k, i) in all.indexed)
        if (fuzzyScore(q, i.detail == null ? i.label : '${i.label} ${i.detail}') case final s?) (s, k, i),
    ]..sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    return [for (final s in scored.take(60)) s.$3];
  }

  void _choose(List<PickerItem> items) {
    final q = _text.text.trim();
    final exact = items.where((i) => i.label.toLowerCase() == q.toLowerCase()).firstOrNull;
    if (widget.spec.freeText != null &&
        q.isNotEmpty &&
        exact == null &&
        (items.isEmpty || widget.spec.choose == null)) {
      final err = widget.spec.freeText!(q);
      if (err != null) {
        setState(() => _error = err);
        return;
      }
      if (widget.spec.multi) {
        setState(() => _text.clear());
      } else {
        widget.onClose();
      }
      return;
    }
    if (items.isEmpty || widget.spec.choose == null) return;
    widget.spec.choose!(items[_sel.clamp(0, items.length - 1)]);
    if (!widget.spec.multi) widget.onClose();
  }

  void _move(int delta, int count) {
    if (count == 0) return;
    setState(() => _sel = (_sel + delta).clamp(0, count - 1));
    if (!_scroll.hasClients) return;
    final top = _sel * _row, view = _scroll.position.viewportDimension;
    if (top < _scroll.offset) {
      _scroll.jumpTo(top);
    } else if (top + _row > _scroll.offset + view) {
      _scroll.jumpTo(top + _row - view);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey;
    final items = _items();
    if (k == LogicalKeyboardKey.arrowDown) {
      _move(1, items.length);
    } else if (k == LogicalKeyboardKey.arrowUp) {
      _move(-1, items.length);
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _choose(items);
    } else if (k == LogicalKeyboardKey.escape) {
      widget.onClose();
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final items = _items();
    final q = _text.text.trim();
    final offerFree =
        widget.spec.freeText != null && q.isNotEmpty && !items.any((i) => i.label.toLowerCase() == q.toLowerCase());
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: widget.onClose,
            child: ColoredBox(color: t.bg.withValues(alpha: .4)),
          ),
        ),
        Align(
          alignment: const Alignment(0, -.5),
          child: Focus(
            onKeyEvent: _onKey,
            child: Container(
              key: const ValueKey('picker'),
              width: 420,
              constraints: const BoxConstraints(maxHeight: 420),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      TickityThemeTokens.s4,
                      TickityThemeTokens.s3,
                      TickityThemeTokens.s4,
                      0,
                    ),
                    child: TText(widget.spec.title, kind: TextKind.small),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(TickityThemeTokens.s3),
                    child: TInput(
                      controller: _text,
                      focusNode: _input,
                      placeholder: widget.spec.placeholder,
                      onChanged: (_) => setState(() {
                        _sel = 0;
                        _error = null;
                      }),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        TickityThemeTokens.s4,
                        0,
                        TickityThemeTokens.s4,
                        TickityThemeTokens.s3,
                      ),
                      child: TText(_error!, color: t.danger, maxLines: 2),
                    ),
                  const TDivider(),
                  if (offerFree)
                    _Row(
                      item: PickerItem('free', widget.spec.multi ? 'Add “$q”' : 'Set to “$q”'),
                      selected: items.isEmpty,
                      onTap: () => _choose(const []),
                    ),
                  Flexible(
                    child: ListView.builder(
                      controller: _scroll,
                      shrinkWrap: true,
                      itemExtent: _row,
                      padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
                      itemCount: items.length,
                      itemBuilder: (context, k) => _Row(
                        item: items[k],
                        selected: k == _sel,
                        multi: widget.spec.multi,
                        onTap: () {
                          setState(() => _sel = k);
                          _choose(items);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({required this.item, required this.selected, required this.onTap, this.multi = false});
  final PickerItem item;
  final bool selected, multi;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return GestureDetector(
      key: ValueKey('pick-${item.id}'),
      onTap: onTap,
      child: Container(
        height: _PickerState._row,
        margin: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s2),
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
        decoration: BoxDecoration(
          color: selected ? t.selected : null,
          borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
        ),
        child: Row(
          children: [
            if (multi)
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(right: TickityThemeTokens.s3),
                decoration: BoxDecoration(
                  color: item.checked ? t.accent : null,
                  border: Border.all(color: item.checked ? t.accent : t.textFaint),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            if (item.leading != null) ...[item.leading!, const SizedBox(width: TickityThemeTokens.s3)],
            Expanded(
              child: Row(
                children: [
                  Flexible(child: TText(item.label)),
                  if (item.detail != null) ...[
                    const SizedBox(width: TickityThemeTokens.s3),
                    Flexible(child: TText(item.detail!, kind: TextKind.small)),
                  ],
                ],
              ),
            ),
            if (!multi && item.checked) TText('✓', color: t.accent),
          ],
        ),
      ),
    );
  }
}

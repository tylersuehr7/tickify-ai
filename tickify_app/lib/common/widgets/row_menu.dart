import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import 'inputs.dart';
import 'menu.dart';

/// A list row's menu: opened by a right click, a Control-click or a [RowButton], shown as a [PopoverMenu] at the
/// pointer or under the button. The keyboard goes back to where it was when the menu closes. Lists' rows (a Library's,
/// a table's cells) share it.
mixin RowMenuHost<T extends StatefulWidget> on State<T> {
  final _controller = OverlayPortalController();
  var _anchor = Rect.zero;
  var _entries = const <MenuEntry>[];
  FocusNode? _returnFocus; // the menu takes the keyboard; it goes back here when the menu closes

  /// Whether the menu is open.
  bool get rowMenuShowing => _controller.isShowing;

  /// Opens the menu with [entries] at [anchor].
  void showRowMenu(Rect anchor, List<MenuEntry> entries) {
    _returnFocus = FocusManager.instance.primaryFocus;
    setState(() {
      _anchor = anchor;
      _entries = entries;
    });
    _controller.show();
  }

  /// Closes the menu.
  void hideRowMenu() {
    if (!_controller.isShowing) return;
    _controller.hide();
    final back = _returnFocus;
    _returnFocus = null;
    if (back != null && back.context != null) back.requestFocus();
    if (mounted) setState(() {});
  }

  /// [then], after the menu closes: what a menu item does.
  VoidCallback closingRowMenu(VoidCallback then) => () {
    hideRowMenu();
    then();
  };

  /// A pointer position as a menu anchor.
  Rect rowMenuAt(Offset global) => Rect.fromLTWH(global.dx, global.dy, 1, 1);

  /// [context]'s box as a menu anchor (a [RowButton]'s).
  Rect rowMenuUnder(BuildContext context) {
    final box = context.findRenderObject()! as RenderBox;
    return box.localToGlobal(Offset.zero) & box.size;
  }

  /// [child], with the menu (keyed [id]) shown over it when open.
  Widget withRowMenu({required String id, required Widget child, double width = 210}) => OverlayPortal(
    controller: _controller,
    overlayChildBuilder: (_) =>
        PopoverMenu(id: id, anchor: _anchor, width: width, entries: _entries, onClose: hideRowMenu),
    child: child,
  );
}

/// A small square button on a row (`⋯`, `+`), shown while the row is hovered.
class RowButton extends StatefulWidget {
  /// Creates the button.
  const RowButton({super.key, required this.glyph, required this.tooltip, required this.onTap});

  /// What it shows.
  final String glyph;

  /// What it does, for screen readers.
  final String tooltip;

  /// What a click does.
  final VoidCallback onTap;

  @override
  State<RowButton> createState() => _RowButtonState();
}

class _RowButtonState extends State<RowButton> {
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
          child: Container(
            width: 24,
            height: 24,
            margin: const EdgeInsets.only(left: ThemeTokens.s1),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: _hover ? t.hover : null,
              borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
            ),
            child: Text(widget.glyph, style: t.body.copyWith(color: _hover ? t.text : t.textDim, fontSize: 14)),
          ),
        ),
      ),
    );
  }
}

/// The field a name is typed in, in place of a row: Enter submits, Esc (or clicking away) cancels. A refused name
/// keeps the field, with [error] under it.
class NameField extends StatefulWidget {
  /// Creates the field.
  const NameField({
    super.key,
    required this.indent,
    required this.leading,
    required this.initial,
    required this.placeholder,
    required this.error,
    required this.onSubmit,
    required this.onCancel,
    this.errorKey = 'name-error',
  });

  /// Space before [leading], to line up with the row it replaces.
  final double indent;

  /// The row's glyph.
  final Widget leading;

  /// The name it starts with (selected).
  final String initial;

  /// Shown while empty.
  final String placeholder;

  /// Why the last name was refused.
  final String? error;

  /// Makes the name; false when refused.
  final Future<bool> Function(String name) onSubmit;

  /// Leaves without a change.
  final VoidCallback onCancel;

  /// The error text's key.
  final String errorKey;

  @override
  State<NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<NameField> {
  late final _text = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.initial.length);
  final _focus = FocusNode(debugLabel: 'name-field');
  var _busy = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && !_busy && mounted) widget.onCancel(); // clicked away
    });
    // The shell holds focus; take it.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _submit(String name) async {
    _busy = true;
    final ok = await widget.onSubmit(name);
    if (!mounted) return;
    _busy = false;
    if (!ok) _focus.requestFocus(); // refused: try another name
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: 3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              SizedBox(width: widget.indent),
              widget.leading,
              const SizedBox(width: ThemeTokens.s3),
              SizedBox(
                width: 320,
                child: Focus(
                  onKeyEvent: (node, e) {
                    if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
                      widget.onCancel();
                      return KeyEventResult.handled;
                    }
                    return KeyEventResult.ignored;
                  },
                  child: TInput(
                    controller: _text,
                    focusNode: _focus,
                    placeholder: widget.placeholder,
                    error: widget.error != null,
                    onSubmitted: _submit,
                  ),
                ),
              ),
            ],
          ),
          if (widget.error case final error?)
            Padding(
              padding: EdgeInsets.only(left: widget.indent + 16 + ThemeTokens.s3, top: 4),
              child: Text(
                error,
                key: ValueKey(widget.errorKey),
                style: t.small.copyWith(color: t.danger),
              ),
            ),
        ],
      ),
    );
  }
}

/// Text input: an EditableText with mouse editing, and the single-line field.
library;

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';

/// An `EditableText` with mouse and touch editing: a click places the caret and takes focus, drag and double-click
/// select. (A bare `EditableText` has no gestures; this is what `TextField` builds on, without Material.)
class TEditable extends StatefulWidget {
  /// Creates the field.
  const TEditable({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.style,
    this.maxLines = 1,
    this.minLines,
    this.autofocus = false,
    this.onChanged,
    this.onSubmitted,
    this.editableKey,
  });

  /// The key of the inner [EditableText], for finding where the caret is drawn (to hang a menu from it).
  final GlobalKey<EditableTextState>? editableKey;

  /// The text.
  final TextEditingController controller;

  /// Focus.
  final FocusNode focusNode;

  /// Text style.
  final TextStyle style;

  /// Lines before it scrolls; null grows without limit (a document).
  final int? maxLines;

  /// Lines it always shows.
  final int? minLines;

  /// Focus on mount.
  final bool autofocus;

  /// Text changed.
  final ValueChanged<String>? onChanged;

  /// Enter pressed (single-line fields only).
  final ValueChanged<String>? onSubmitted;

  @override
  State<TEditable> createState() => _TEditableState();
}

class _TEditableState extends State<TEditable> implements TextSelectionGestureDetectorBuilderDelegate {
  final _ownKey = GlobalKey<EditableTextState>();

  @override
  GlobalKey<EditableTextState> get editableTextKey => widget.editableKey ?? _ownKey;
  @override
  bool get forcePressEnabled => false;
  @override
  bool get selectionEnabled => true;

  late final _gestures = TextSelectionGestureDetectorBuilder(delegate: this);

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return _gestures.buildGestureDetector(
      behavior: HitTestBehavior.translucent,
      child: EditableText(
        key: editableTextKey,
        controller: widget.controller,
        focusNode: widget.focusNode,
        autofocus: widget.autofocus,
        style: widget.style,
        cursorColor: t.accent,
        backgroundCursorColor: t.textFaint,
        selectionColor: t.accent.withValues(alpha: .28),
        maxLines: widget.maxLines,
        minLines: widget.minLines,
        keyboardType: widget.maxLines == 1 ? TextInputType.text : TextInputType.multiline,
        textInputAction: widget.maxLines == 1 ? TextInputAction.done : TextInputAction.newline,
        rendererIgnoresPointer: true,
        onSubmitted: widget.onSubmitted,
        onChanged: widget.onChanged,
      ),
    );
  }
}

/// A single-line text input, with a placeholder and a focus ring.
class TInput extends StatefulWidget {
  /// Creates an input.
  const TInput({
    super.key,
    this.controller,
    this.placeholder = '',
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.focusNode,
    this.error = false,
  });

  /// The field's focus node (one is made if null).
  final FocusNode? focusNode;

  /// The text.
  final TextEditingController? controller;

  /// Shown when empty.
  final String placeholder;

  /// Focus on mount.
  final bool autofocus;

  /// Enter pressed.
  final ValueChanged<String>? onSubmitted;

  /// Text changed.
  final ValueChanged<String>? onChanged;

  /// Outline the field as invalid.
  final bool error;

  @override
  State<TInput> createState() => _TInputState();
}

class _TInputState extends State<TInput> {
  late final _controller = widget.controller ?? TextEditingController();
  late final _focus = widget.focusNode ?? FocusNode();

  void _rebuild() => setState(() {});

  @override
  void initState() {
    super.initState();
    _focus.addListener(_rebuild);
    _controller.addListener(_rebuild);
  }

  @override
  void dispose() {
    _focus.removeListener(_rebuild);
    _controller.removeListener(_rebuild);
    if (widget.focusNode == null) _focus.dispose();
    if (widget.controller == null) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ring = widget.error ? t.danger : t.accent;
    return AnimatedContainer(
      duration: ThemeTokens.quick,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4 - 1),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: _focus.hasFocus || widget.error ? ring : t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radius),
        boxShadow: _focus.hasFocus ? [BoxShadow(color: ring.withValues(alpha: .22), spreadRadius: 3)] : null,
      ),
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_controller.text.isEmpty)
            IgnorePointer(
              child: Text(widget.placeholder, style: t.body.copyWith(color: t.textFaint)),
            ),
          TEditable(
            controller: _controller,
            focusNode: _focus,
            autofocus: widget.autofocus,
            style: t.body,
            onSubmitted: widget.onSubmitted,
            onChanged: widget.onChanged,
          ),
        ],
      ),
    );
  }
}

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../theme.dart';
import '../widgets.dart';
import 'prose_style.dart';

/// A prose section of a note (an issue's Description or Scope, a milestone's Description): its heading, then its
/// text rendered, and on click its Markdown to edit in place. ⌘↵ or leaving the field saves ([onSave] gets the new
/// text, and writes only that section); Esc puts it back.
class ProseSection extends StatefulWidget {
  /// Creates the section.
  const ProseSection({
    super.key,
    required this.heading,
    required this.text,
    required this.writable,
    required this.render,
    required this.onSave,
    this.placeholder,
    this.startEditing = false,
    this.removeWhenEmpty = false,
    this.onCancel,
  });

  /// The section's name, shown as its heading.
  final String heading;

  /// Its Markdown.
  final String text;

  /// Whether a click edits it.
  final bool writable;

  /// Renders Markdown (the heading and the text) as the page does.
  final Widget Function(String markdown) render;

  /// Saves the edited text (trimmed); called only when it changed.
  final ValueChanged<String> onSave;

  /// What an empty, editable section says; "Add" and the heading when null.
  final String? placeholder;

  /// Opens it to edit as soon as it is shown: a section just added.
  final bool startEditing;

  /// Left empty, [onSave] is called (with empty text) even when it was empty before: a section that goes when it
  /// has no text.
  final bool removeWhenEmpty;

  /// Esc: the edit was dropped.
  final VoidCallback? onCancel;

  @override
  State<ProseSection> createState() => _ProseSectionState();
}

class _ProseSectionState extends State<ProseSection> {
  final _text = TextEditingController();
  late final _focus = FocusNode(debugLabel: 'section-${widget.heading}', onKeyEvent: _onKey);
  var _editing = false, _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _finish(save: true);
    });
    if (widget.startEditing && widget.writable) {
      _text.text = widget.text.trim();
      _editing = true;
      _takeFocus();
    }
  }

  // The shell holds focus; take it once the field is there.
  void _takeFocus() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted) _focus.requestFocus();
  });

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    _text.text = widget.text.trim();
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    setState(() => _editing = true);
    _takeFocus();
  }

  void _finish({required bool save}) {
    if (!_editing) return;
    setState(() => _editing = false);
    final next = _text.text.trim();
    if (save && (next != widget.text.trim() || (next.isEmpty && widget.removeWhenEmpty))) widget.onSave(next);
    if (!save) widget.onCancel?.call();
    // Back to the shell's keys (J/K, Esc).
    if (_focus.hasFocus) Focus.maybeOf(context, createDependency: false)?.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _finish(save: false);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isMetaPressed) {
      _finish(save: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final empty = widget.text.trim().isEmpty;
    final Widget content;
    if (_editing) {
      content = Container(
        key: ValueKey('section-editor-${widget.heading}'),
        padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s2),
        decoration: BoxDecoration(
          color: t.raised,
          border: Border.all(color: t.accent),
          borderRadius: BorderRadius.circular(ThemeTokens.radius),
          boxShadow: [BoxShadow(color: t.accent.withValues(alpha: .18), spreadRadius: 3)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TEditable(
              controller: _text,
              focusNode: _focus,
              style: ProseTheme.of(context).bodyStyle(t),
              maxLines: null,
              minLines: 3,
            ),
            const SizedBox(height: ThemeTokens.s2),
            Text('Markdown · ⌘↵ or click away to save · esc to cancel', style: t.small.copyWith(color: t.textFaint)),
          ],
        ),
      );
    } else if (empty) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
        child: Text(
          widget.writable ? widget.placeholder ?? 'Add ${widget.heading.toLowerCase()}…' : 'Nothing yet',
          style: t.body.copyWith(color: t.textFaint),
        ),
      );
    } else {
      content = widget.render(widget.text);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.render('## ${widget.heading}'),
        if (_editing || !widget.writable)
          content
        else
          MouseRegion(
            cursor: SystemMouseCursors.text,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              key: ValueKey('section-edit-${widget.heading}'),
              behavior: HitTestBehavior.opaque,
              onTap: _start,
              child: AnimatedContainer(
                duration: ThemeTokens.quick,
                // The hover wash reaches a little past the text, so the text itself does not move.
                transform: Matrix4.translationValues(-ThemeTokens.s2, 0, 0),
                padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2),
                decoration: BoxDecoration(
                  color: _hover ? t.hover : null,
                  borderRadius: BorderRadius.circular(ThemeTokens.radius),
                ),
                child: content,
              ),
            ),
          ),
      ],
    );
  }
}

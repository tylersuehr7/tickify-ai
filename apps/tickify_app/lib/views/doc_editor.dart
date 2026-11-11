import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'embeds.dart';
import 'markdown_view.dart';
import 'shell_scope.dart';

/// Whether [body] has nothing but (at most) a heading: a document just created.
bool isBlankBody(String body) {
  final t = body.trim();
  return t.isEmpty || RegExp(r'^#[^\n]*$').hasMatch(t);
}

/// A Markdown note you read and write: documents (Resources), project overviews (README). Reads as rendered
/// Markdown; Edit (E, or double-click) shows the source, saved as you type (Esc or ⌘E goes back to reading).
///
/// Only the body is written; the frontmatter's bytes are never touched (F-33). A save carries the hash the text was
/// read from, so when something else (Obsidian, an agent) changed the file meanwhile, nothing is overwritten:
/// the editor says so and offers theirs or yours.
class DocEditor extends StatefulWidget {
  /// Creates the editor for the note at [path].
  const DocEditor({
    super.key,
    required this.controller,
    required this.nav,
    required this.path,
    this.showTitle = true,
    this.showPath = true,
  });

  /// App state.
  final WorkspaceController controller;

  /// Navigation (links).
  final Nav nav;

  /// Workspace-relative path.
  final String path;

  /// Whether reading shows the note's title above its body.
  final bool showTitle;

  /// Whether the path is shown above the title.
  final bool showPath;

  @override
  State<DocEditor> createState() => _DocEditorState();
}

enum _Save { saved, unsaved, saving, failed }

class _DocEditorState extends State<DocEditor> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'doc-editor');
  final _scroll = ScrollController();
  ShellScope? _scope;
  Timer? _debounce;
  var _editing = false;
  var _disposed = false;
  var _dirty = false;
  var _saving = false;
  var _status = _Save.saved;

  /// The hash of the note this text was read from (the base of the next save).
  String? _hash;

  /// The latest text, kept apart from the field so a save after dispose never reads a disposed controller.
  var _latest = '';

  /// The file changed under unsaved edits.
  var _external = false;

  WorkspaceController get _c => widget.controller;
  Note? get _note => _c.workspace?.notes[widget.path];
  bool get _writable => _c.workspace?.info.writable ?? false;

  @override
  void initState() {
    super.initState();
    final n = _note;
    if (n != null) {
      _latest = noteBodyText(n);
      _text.text = _latest;
      _hash = n.hash;
      _editing = _writable && isBlankBody(_latest);
    }
    _c.addListener(_onController);
    if (_editing) _startEditing();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _scope = ShellScope.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _scope?.keys.value = _onMainKey);
  }

  @override
  void dispose() {
    _disposed = true;
    _c.removeListener(_onController);
    _debounce?.cancel();
    if (_scope?.keys.value == _onMainKey) _scope?.keys.value = null;
    if (_dirty && !_external) unawaited(_save());
    _text.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _set(VoidCallback f) {
    if (!_disposed && mounted) setState(f);
  }

  /// The main view's first say on keys while reading: E starts editing.
  KeyEventResult _onMainKey(LogicalKeyboardKey key) {
    final meta = HardwareKeyboard.instance.isMetaPressed;
    if (key == LogicalKeyboardKey.keyE && _writable && _note != null && !_editing) {
      _startEditing();
      return KeyEventResult.handled;
    }
    if (meta && key == LogicalKeyboardKey.keyE) return KeyEventResult.ignored;
    return KeyEventResult.ignored;
  }

  void _startEditing() {
    if (!_writable) return;
    _set(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || !mounted) return;
      _focus.requestFocus();
      _text.selection = TextSelection.collapsed(offset: _text.text.length);
    });
  }

  void _stopEditing() {
    unawaited(_save());
    _set(() => _editing = false);
    _focus.unfocus();
    // Hand the keyboard back to the shell (J/K, Esc…).
    FocusManager.instance.rootScope.requestFocus();
  }

  /// The note changed on disk: our own save landing is not news; anything else is adopted when there is nothing
  /// unsaved, or offered as a choice when there is.
  void _onController() {
    if (_saving) return;
    final n = _note;
    if (n == null || n.hash == _hash) return;
    if (_dirty) {
      _set(() => _external = true);
    } else {
      _adopt(n);
    }
  }

  void _adopt(Note n) {
    _latest = noteBodyText(n);
    _hash = n.hash;
    _text.value = TextEditingValue(
      text: _latest,
      selection: TextSelection.collapsed(offset: _latest.length.clamp(0, _latest.length)),
    );
    _set(() {
      _dirty = false;
      _external = false;
      _status = _Save.saved;
    });
  }

  void _changed(String text) {
    _latest = text;
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 700), _save);
    _set(() {
      _dirty = true;
      if (!_external) _status = _Save.unsaved;
    });
  }

  Future<void> _save() async {
    _debounce?.cancel();
    if (!_dirty || _saving || _external) return;
    final body = _latest;
    _saving = true;
    _set(() => _status = _Save.saving);
    final r = await _c.apply(WriteBody(widget.path, body, baseHash: _hash), history: false, announce: false);
    _saving = false;
    switch (r) {
      case Applied():
        _hash = _note?.hash ?? _hash;
        if (_latest == body) {
          _set(() {
            _dirty = false;
            _status = _Save.saved;
          });
        } else {
          unawaited(_save()); // typed while saving
        }
      case Rejected(:final problem) when problem.code == 'note-changed':
        _set(() {
          _external = true;
          _status = _Save.failed;
        });
      case Rejected() || Conflict():
        _set(() => _status = _Save.failed);
    }
  }

  void _keepMine() {
    _hash = _note?.hash;
    _set(() => _external = false);
    unawaited(_save());
  }

  KeyEventResult _onEditorKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    final k = e.logicalKey, meta = HardwareKeyboard.instance.isMetaPressed;
    if (k == LogicalKeyboardKey.escape || (meta && k == LogicalKeyboardKey.keyE)) {
      _stopEditing();
      return KeyEventResult.handled;
    }
    if (meta && k == LogicalKeyboardKey.keyS) {
      unawaited(_save());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final ws = _c.workspace, n = _note;
        if (ws == null || n == null) {
          return Center(child: TText('${widget.path} is not in the workspace', kind: TextKind.dim));
        }
        String? resolve(String target) {
          final r = ws.resolver.resolve(target.split('#').first);
          return r is Resolved ? r.path : null;
        }

        final label = switch (_status) {
          _Save.saved => 'Saved',
          _Save.unsaved => 'Editing…',
          _Save.saving => 'Saving…',
          _Save.failed => 'Not saved',
        };
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(
                TickityThemeTokens.s6,
                TickityThemeTokens.s4,
                TickityThemeTokens.s6,
                TickityThemeTokens.s3,
              ),
              child: Row(
                children: [
                  if (widget.showPath) Expanded(child: TText(widget.path, kind: TextKind.small)) else const Spacer(),
                  if (_editing)
                    Padding(
                      padding: const EdgeInsets.only(right: TickityThemeTokens.s4),
                      child: Text(
                        label,
                        key: const ValueKey('save-status'),
                        style: t.small.copyWith(color: _status == _Save.failed ? t.danger : t.textFaint),
                      ),
                    ),
                  if (_writable)
                    TSegmented(
                      options: const ['Read', 'Edit'],
                      selected: _editing ? 1 : 0,
                      onSelect: (k) => k == 1 ? _startEditing() : _stopEditing(),
                    ),
                ],
              ),
            ),
            if (_external)
              Container(
                key: const ValueKey('doc-external'),
                margin: const EdgeInsets.fromLTRB(
                  TickityThemeTokens.s6,
                  0,
                  TickityThemeTokens.s6,
                  TickityThemeTokens.s3,
                ),
                padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s3),
                decoration: BoxDecoration(
                  color: t.warning.withValues(alpha: .12),
                  border: Border.all(color: t.warning.withValues(alpha: .45)),
                  borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
                ),
                child: Row(
                  children: [
                    const Expanded(child: TText('This file changed on disk while you were editing it.')),
                    TButton('Load theirs', kind: ButtonKind.ghost, onPressed: () => _adopt(n)),
                    const SizedBox(width: TickityThemeTokens.s2),
                    TButton('Keep mine', onPressed: _keepMine),
                  ],
                ),
              ),
            Expanded(
              child: ListView(
                key: const ValueKey('doc'),
                controller: _scroll,
                padding: const EdgeInsets.fromLTRB(
                  TickityThemeTokens.s6,
                  TickityThemeTokens.s3,
                  TickityThemeTokens.s6,
                  TickityThemeTokens.s6 * 2,
                ),
                children: [
                  Align(
                    alignment: Alignment.topLeft,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 820),
                      child: _editing ? _editor(t) : _reader(context, ws, n, resolve),
                    ),
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _editor(TickityThemeTokens t) {
    final style = t.body.copyWith(fontSize: 14, height: 1.65, letterSpacing: -0.1);
    return Focus(
      onKeyEvent: _onEditorKey,
      child: ConstrainedBox(
        key: const ValueKey('doc-editor'),
        constraints: const BoxConstraints(minHeight: 420),
        child: GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: () {
            // A click below the text: caret to the end.
            if (!_focus.hasFocus) _startEditing();
          },
          child: Stack(
            children: [
              if (_text.text.isEmpty)
                IgnorePointer(
                  child: Text(
                    'Write Markdown. [[Links]] to issues and notes work.',
                    style: style.copyWith(color: t.textFaint),
                  ),
                ),
              TEditable(
                controller: _text,
                focusNode: _focus,
                style: style,
                maxLines: null,
                minLines: 20,
                onChanged: (v) {
                  _changed(v);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _reader(BuildContext context, Workspace ws, Note n, String? Function(String) resolve) {
    final t = TickifyTheme.of(context);
    final body = noteBody(n);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: _writable ? _startEditing : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.showTitle) ...[
            TText(n.h1 ?? p.basenameWithoutExtension(widget.path), kind: TextKind.title, maxLines: null),
            const SizedBox(height: TickityThemeTokens.s4),
          ],
          if (body.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: TickityThemeTokens.s4),
              child: _writable
                  ? Row(
                      children: [
                        Text('Nothing written yet. ', style: t.dim),
                        MouseRegion(
                          cursor: SystemMouseCursors.click,
                          child: GestureDetector(
                            onTap: _startEditing,
                            child: Text('Start writing', style: t.dim.copyWith(color: t.accent)),
                          ),
                        ),
                      ],
                    )
                  : Text('Nothing written yet.', style: t.dim),
            )
          else
            MarkdownView(
              body,
              embed: boardEmbeds(widget.controller, widget.nav, fromPath: widget.path),
              linkable: (target) => resolve(target) != null,
              onLink: (target) {
                final to = resolve(target);
                if (to != null) widget.nav.go(targetForPath(ws, to));
              },
            ),
        ],
      ),
    );
  }
}

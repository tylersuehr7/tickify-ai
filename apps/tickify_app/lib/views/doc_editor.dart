import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'embeds.dart';
import 'markdown_view.dart';
import 'md_blocks.dart';
import 'shell_scope.dart';

/// Whether [body] has nothing but (at most) a heading: a document just created.
bool isBlankBody(String body) {
  final t = body.trim();
  return t.isEmpty || RegExp(r'^#[^\n]*$').hasMatch(t);
}

/// A Markdown note you read and write in the same place: documents (Resources), project overviews (README),
/// milestones. It is shown rendered; click a paragraph, heading, list or table and just that block turns into its
/// Markdown source to edit, then renders again (Esc, or click elsewhere). ↑/↓ at the edge of a block move to the
/// neighbouring one, a blank line splits a block, Backspace at its start joins it to the one before. Changes are
/// saved as you type.
///
/// Only the body is written, and blocks you did not touch stay byte for byte as they were; the frontmatter is never
/// touched (F-33). A save carries the hash the text was read from, so when something else (Obsidian, an agent)
/// changed the file meanwhile, nothing is overwritten: the editor says so and offers theirs or yours.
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

  /// Whether the note's own `# Title` heading (and a `**Project:**` line under it) is shown; when not, they stay in
  /// the file, hidden.
  final bool showTitle;

  /// Whether the path is shown above the note.
  final bool showPath;

  @override
  State<DocEditor> createState() => _DocEditorState();
}

enum _Save { saved, unsaved, saving, failed }

/// Styles heading lines (`#`…`######`) of the block being edited like they render, markers dimmed.
class _BlockController extends TextEditingController {
  _BlockController({required this.dim});

  /// The marker color.
  Color dim;

  static const _sizes = [20.0, 16.0, 14.0, 13.0, 13.0, 13.0];

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    if (value.composing.isValid && !value.composing.isCollapsed && withComposing) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final base = style ?? const TextStyle();
    final lines = text.split('\n');
    return TextSpan(
      style: base,
      children: [
        for (final (k, line) in lines.indexed) ...[
          () {
            final m = RegExp(r'^(#{1,6})(\s+)(.*)$').firstMatch(line);
            if (m == null) return TextSpan(text: line);
            final heading = base.copyWith(fontSize: _sizes[m[1]!.length - 1], fontWeight: FontWeight.w600);
            return TextSpan(
              style: heading,
              children: [
                TextSpan(
                  text: '${m[1]}${m[2]}',
                  style: heading.copyWith(color: dim),
                ),
                TextSpan(text: m[3]),
              ],
            );
          }(),
          if (k < lines.length - 1) const TextSpan(text: '\n'),
        ],
      ],
    );
  }
}

class _DocEditorState extends State<DocEditor> {
  late final _text = _BlockController(dim: const Color(0xFF888888));
  final _focus = FocusNode(debugLabel: 'doc-editor');
  final _scroll = ScrollController();
  ShellScope? _scope;
  Timer? _debounce;
  var _disposed = false;
  var _dirty = false;
  var _saving = false;
  var _status = _Save.saved;

  /// The body as blocks, and the block being edited (null: none).
  var _doc = const MdDoc('', []);
  int? _active;

  /// When the empty block being edited was added at the end only to type into: the gap the last real block had.
  String? _tailGap;

  /// The hash of the note this text was read from (the base of the next save).
  String? _hash;

  /// The latest body, kept apart from the blocks so a save after dispose never reads a disposed controller.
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
      _doc = splitBlocks(_latest);
      _hash = n.hash;
      if (_writable && isBlankBody(_latest)) _openTail();
    }
    _c.addListener(_onController);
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

  // ---- blocks ----

  /// Whether block [i] stays out of sight: the note's own title and the `**Project:**` line under it.
  bool _hidden(int i) {
    if (widget.showTitle || _doc.blocks.isEmpty) return false;
    final first = _doc.blocks.first.text;
    final titled = RegExp(r'^# [^\n]*$').hasMatch(first);
    if (i == 0) return titled;
    return titled && i == 1 && _doc.blocks[1].text.startsWith('**Project:**');
  }

  /// Puts the cursor in block [i] at [caret] (null: the end).
  void _activate(int i, {int? caret}) {
    if (!_writable || i < 0 || i >= _doc.blocks.length) return;
    final target = _prune(i);
    final text = _doc.blocks[target].text;
    _text.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: (caret ?? text.length).clamp(0, text.length)),
    );
    _set(() => _active = target);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_disposed && mounted && _active != null) _focus.requestFocus();
    });
  }

  /// Leaves the active block, dropping it when nothing was typed into the empty block added to type in. [keep] is a
  /// block index to follow through the removal; returns where it is afterwards.
  int _prune(int keep) {
    final a = _active;
    if (a == null) return keep;
    var out = keep;
    if (_tailGap != null && a == _doc.blocks.length - 1 && _doc.blocks[a].text.isEmpty) {
      final restored = _doc.remove(a);
      final blocks = [...restored.blocks];
      if (blocks.isNotEmpty) blocks[blocks.length - 1] = blocks.last.copyWith(gap: _tailGap);
      _doc = MdDoc(restored.lead, blocks);
      if (out > a) out--;
      _sync();
    }
    _tailGap = null;
    return out;
  }

  /// Appends an empty block to type into (after a blank line) and makes it active.
  void _openTail() {
    if (!_writable) return;
    final blocks = [...(_doc.blocks)];
    if (blocks.isNotEmpty && blocks.last.text.isEmpty) {
      _activate(blocks.length - 1);
      return;
    }
    _tailGap = blocks.isEmpty ? '' : blocks.last.gap;
    if (blocks.isNotEmpty && '\n'.allMatches(blocks.last.gap).length < 2) {
      blocks[blocks.length - 1] = blocks.last.copyWith(gap: '\n\n');
    }
    blocks.add(const MdBlock('', ''));
    _doc = MdDoc(_doc.lead, blocks);
    _activate(blocks.length - 1);
  }

  void _deactivate() {
    if (_active == null) return;
    _prune(0);
    _set(() => _active = null);
    // Hand the keyboard back to the shell (J/K, Esc…): the nearest enclosing Focus.
    final shell = Focus.maybeOf(context, createDependency: false);
    if (shell != null && shell != _focus) {
      shell.requestFocus();
    } else {
      _focus.unfocus();
    }
  }

  /// Recomputes the body from the blocks; a change is an edit to save.
  void _sync() {
    final body = _doc.join();
    if (body == _latest) return;
    _changed(body);
  }

  /// The text of the active block changed: a blank line splits it, anything else just updates it.
  void _edited(String text) {
    final a = _active;
    if (a == null) return;
    _tailGap = text.isEmpty ? _tailGap : null; // typed into: it is a real block now
    final caret = _text.selection.baseOffset;
    final pieces = splitEdited(text, _doc.blocks[a].gap);
    _doc = _doc.replace(a, [for (final p in pieces) p.block]);
    if (pieces.length > 1) {
      var k = 0;
      for (final (i, p) in pieces.indexed) {
        if (p.start <= caret) k = i;
      }
      final piece = pieces[k];
      final offset = (caret - piece.start).clamp(0, piece.block.text.length);
      _text.value = TextEditingValue(
        text: piece.block.text,
        selection: TextSelection.collapsed(offset: offset),
      );
      _set(() => _active = a + k);
    }
    _sync();
  }

  /// The visible neighbours of block [i] in direction [d], or -1.
  int _neighbour(int i, int d) {
    for (var k = i + d; k >= 0 && k < _doc.blocks.length; k += d) {
      if (!_hidden(k)) return k;
    }
    return -1;
  }

  /// The main view's first say on keys while nothing is being typed: E starts editing.
  KeyEventResult _onMainKey(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.keyE && _writable && _note != null && _active == null) {
      final first = [for (var i = 0; i < _doc.blocks.length; i++) i].where((i) => !_hidden(i)).firstOrNull;
      first == null ? _openTail() : _activate(first);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  KeyEventResult _onEditorKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
    final k = e.logicalKey, hw = HardwareKeyboard.instance;
    final a = _active, sel = _text.selection;
    if (e is KeyDownEvent && k == LogicalKeyboardKey.escape) {
      _deactivate();
      return KeyEventResult.handled;
    }
    if (e is KeyDownEvent && hw.isMetaPressed && k == LogicalKeyboardKey.keyS) {
      unawaited(_save());
      return KeyEventResult.handled;
    }
    if (a == null || !sel.isCollapsed || hw.isMetaPressed || hw.isShiftPressed || hw.isAltPressed) {
      return KeyEventResult.ignored;
    }
    final text = _text.text, at = sel.baseOffset;
    if (k == LogicalKeyboardKey.arrowUp && !text.substring(0, at).contains('\n')) {
      final to = _neighbour(a, -1);
      if (to >= 0) _activate(to);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.arrowDown && !text.substring(at).contains('\n')) {
      final to = _neighbour(a, 1);
      if (to >= 0) _activate(to, caret: 0);
      return KeyEventResult.handled;
    }
    if (k == LogicalKeyboardKey.backspace && at == 0) {
      final to = _neighbour(a, -1);
      if (to < 0) return KeyEventResult.handled;
      final before = _doc.blocks[to].text, here = _doc.blocks[a].text;
      final joined = before.isEmpty || here.isEmpty ? '$before$here' : '$before\n$here';
      // The previous block takes this one's text and gap (the document's end, if this was the last block).
      final gap = _doc.blocks[a].gap;
      _doc = _doc.replace(a, const []);
      _doc = _doc.replace(to, [MdBlock(joined, gap)]);
      _tailGap = null;
      _sync();
      _activate(to, caret: before.length);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  // ---- saving ----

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
    _doc = splitBlocks(_latest);
    _tailGap = null;
    _active = null;
    _set(() {
      _dirty = false;
      _external = false;
      _status = _Save.saved;
    });
    if (_writable && isBlankBody(_latest)) _openTail();
  }

  void _changed(String body) {
    _latest = body;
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

  // ---- build ----

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    _text.dim = t.textFaint;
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
                  if (_writable)
                    Text(
                      label,
                      key: const ValueKey('save-status'),
                      style: t.small.copyWith(color: _status == _Save.failed ? t.danger : t.textFaint),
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
                      child: _body(context, t, ws, resolve),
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

  Widget _body(BuildContext context, TickityThemeTokens t, Workspace ws, String? Function(String) resolve) {
    final blocks = _doc.blocks;
    final visible = [
      for (var i = 0; i < blocks.length; i++)
        if (!_hidden(i)) i,
    ];
    final style = t.body;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final i in visible)
          if (i == _active)
            Padding(
              key: const ValueKey('block-editor'),
              padding: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: t.hover,
                  borderRadius: BorderRadius.circular(TickityThemeTokens.radius - 2),
                ),
                child: Focus(
                  onKeyEvent: _onEditorKey,
                  child: TEditable(
                    controller: _text,
                    focusNode: _focus,
                    style: style,
                    maxLines: null,
                    onChanged: _edited,
                  ),
                ),
              ),
            )
          else
            MouseRegion(
              key: ValueKey('block-$i'),
              cursor: _writable ? SystemMouseCursors.text : MouseCursor.defer,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _writable ? () => _activate(i) : null,
                child: blocks[i].text.trim().isEmpty
                    ? const SizedBox(height: TickityThemeTokens.s4)
                    : MarkdownView(
                        blocks[i].text,
                        embed: boardEmbeds(widget.controller, widget.nav, fromPath: widget.path),
                        linkable: (target) => resolve(target) != null,
                        onLink: (target) {
                          final to = resolve(target);
                          if (to != null) widget.nav.go(targetForPath(ws, to));
                        },
                      ),
              ),
            ),
        if (visible.isEmpty && !_writable)
          Padding(
            padding: const EdgeInsets.only(top: TickityThemeTokens.s4),
            child: Text('Nothing written yet.', style: t.dim),
          ),
        if (_writable)
          GestureDetector(
            key: const ValueKey('doc-tail'),
            behavior: HitTestBehavior.opaque,
            onTap: _openTail,
            child: SizedBox(
              height: visible.isEmpty ? 160 : 240,
              child: visible.isEmpty && _active == null
                  ? Padding(
                      padding: const EdgeInsets.only(top: TickityThemeTokens.s4),
                      child: Text('Nothing written yet. Click to start writing.', style: t.dim),
                    )
                  : null,
            ),
          ),
      ],
    );
  }
}

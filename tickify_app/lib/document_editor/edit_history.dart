/// Undo and redo for a whole document, across blocks: each step is the document as it was, which block was being
/// edited and where the caret was. Typing in one block is one step until a pause or a new word; anything else (a
/// split, a join, a format, moving or deleting blocks) is a step of its own.
library;

import 'package:flutter/services.dart';

import 'markdown_blocks.dart';

/// The document at one moment: its blocks, the block being edited (null: none) and the selection in it.
typedef EditorSnapshot = ({MdDoc doc, int? active, TextSelection selection});

/// What kind of change a step was, for deciding when typing runs together.
enum EditKind {
  /// Characters typed into a block.
  typing,

  /// Anything else: each one is its own step.
  other,
}

/// The undo and redo stacks of one editor.
class EditHistory {
  /// Creates an empty history; at most [limit] steps are kept.
  EditHistory({this.limit = 200, this.pause = const Duration(seconds: 1)});

  /// How many steps are kept.
  final int limit;

  /// How long a gap in typing starts a new step.
  final Duration pause;

  final _undo = <EditorSnapshot>[];
  final _redo = <EditorSnapshot>[];
  DateTime? _lastTyped;
  int? _lastBlock;

  /// Whether [undo] has something to undo.
  bool get canUndo => _undo.isNotEmpty;

  /// Whether [redo] has something to redo.
  bool get canRedo => _redo.isNotEmpty;

  /// Records [before] (the document just before a change of [kind]) as an undo step. Typing into the same block
  /// within [pause] of the last keystroke, not starting a new word, continues the current step instead.
  void record(EditorSnapshot before, EditKind kind, {required DateTime now, String typed = ''}) {
    final continues =
        kind == EditKind.typing &&
        _undo.isNotEmpty &&
        _lastBlock == before.active &&
        _lastTyped != null &&
        now.difference(_lastTyped!) < pause &&
        !typed.startsWith(' ');
    if (!continues) {
      _undo.add(before);
      if (_undo.length > limit) _undo.removeAt(0);
    }
    _redo.clear();
    _lastTyped = kind == EditKind.typing ? now : null;
    _lastBlock = before.active;
  }

  /// The document to go back to, given the [current] one (which redo then returns to); null when there is none.
  EditorSnapshot? undo(EditorSnapshot current) => _move(_undo, _redo, current);

  /// The document to go forward to again; null when there is none.
  EditorSnapshot? redo(EditorSnapshot current) => _move(_redo, _undo, current);

  EditorSnapshot? _move(List<EditorSnapshot> from, List<EditorSnapshot> to, EditorSnapshot current) {
    if (from.isEmpty) return null;
    to.add(current);
    _lastTyped = null;
    return from.removeLast();
  }

  /// Forgets everything (the file was replaced by someone else's version).
  void clear() {
    _undo.clear();
    _redo.clear();
    _lastTyped = null;
  }
}

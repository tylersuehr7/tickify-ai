import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/document_editor/edit_history.dart';
import 'package:tickify_app/document_editor/markdown_blocks.dart';

EditorSnapshot snap(String body, {int? active = 0}) =>
    (doc: splitBlocks(body), active: active, selection: const TextSelection.collapsed(offset: 0));

void main() {
  final t0 = DateTime(2026, 11, 11, 12);

  test('typing in one block without a pause is one step; undo and redo walk it', () {
    final h = EditHistory();
    h.record(snap('a'), EditKind.typing, now: t0, typed: 'b');
    h.record(snap('ab'), EditKind.typing, now: t0.add(const Duration(milliseconds: 300)), typed: 'c');
    final back = h.undo(snap('abc'))!;
    expect(back.doc.join(), 'a');
    expect(h.canUndo, isFalse);
    expect(h.redo(back)!.doc.join(), 'abc');
  });

  test('a pause, a new word, another block, or a structural change starts a new step', () {
    final h = EditHistory();
    h.record(snap('a'), EditKind.typing, now: t0, typed: 'b');
    h.record(snap('ab'), EditKind.typing, now: t0.add(const Duration(seconds: 2)), typed: 'c'); // pause
    h.record(snap('abc'), EditKind.typing, now: t0.add(const Duration(seconds: 2)), typed: ' '); // new word
    h.record(snap('abc ', active: 1), EditKind.typing, now: t0.add(const Duration(seconds: 2)), typed: 'x'); // block
    h.record(snap('abc x'), EditKind.other, now: t0.add(const Duration(seconds: 2)));
    var n = 0;
    var at = snap('end');
    for (var s = h.undo(at); s != null; s = h.undo(at)) {
      at = s;
      n++;
    }
    expect(n, 5);
    expect(at.doc.join(), 'a');
  });

  test('a new change after an undo drops what redo had', () {
    final h = EditHistory();
    h.record(snap('a'), EditKind.other, now: t0);
    h.undo(snap('b'));
    expect(h.canRedo, isTrue);
    h.record(snap('a'), EditKind.other, now: t0);
    expect(h.canRedo, isFalse);
  });
}

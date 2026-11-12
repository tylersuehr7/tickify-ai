import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/document_editor/markdown_blocks.dart';

void main() {
  const samples = [
    '',
    '\n',
    '\n\n',
    'one',
    'one\n',
    '\n\nlead\n\ntail\n\n\n',
    '# T\n\nA paragraph\nof two lines.\n\n- a\n- b\n\n- c\n',
    '```dart\nvoid main() {\n\n  print(1);\n}\n```\n\nafter\n',
    '~~~\nunclosed fence\n\nstays one block',
    '| a | b |\n| - | - |\n| 1 | 2 |\n\ntext',
    '  \n   \nblank lines with spaces\n  \n\nnext',
    'no trailing newline\n\nlast',
    '![[Orbit/Projects/P/Board.base#M1]]\n\n## Summary\nWritten.\n',
    '\n# Vision\n\n## Goals\nRead every vault without surprises.\n',
  ];

  test('splitting then joining reproduces the source byte for byte', () {
    for (final s in samples) {
      expect(splitBlocks(s).join(), s, reason: s.replaceAll('\n', r'\n'));
    }
    // CRLF is normalised before it gets here (noteBodyText); a stray CR still round-trips.
    expect(splitBlocks('a\r\n\r\nb\r\n'.replaceAll('\r\n', '\n')).join(), 'a\n\nb\n');
    expect(splitBlocks('a\r\nb').join(), 'a\r\nb');
  });

  test('blocks are runs of lines without a blank line; fences hold blank lines', () {
    expect(
      [for (final b in splitBlocks(samples[6]).blocks) b.text],
      ['# T', 'A paragraph\nof two lines.', '- a\n- b', '- c'],
    );
    expect(splitBlocks(samples[7]).blocks.map((b) => b.text), [
      '```dart\nvoid main() {\n\n  print(1);\n}\n```',
      'after',
    ]);
    expect(splitBlocks(samples[8]).blocks, hasLength(1));
    expect(splitBlocks(samples[9]).blocks.map((b) => b.text.split('\n').length), [3, 1]);
    expect(splitBlocks(samples[5]).lead, '\n\n');
  });

  test('gaps carry the line break and the blank lines after a block', () {
    final d = splitBlocks('a\n\n\nb\n');
    expect(d.blocks.map((b) => b.gap), ['\n\n\n', '\n']);
  });

  test('replacing a block with its own text changes nothing; other blocks stay identical', () {
    for (final s in samples) {
      final d = splitBlocks(s);
      for (var i = 0; i < d.blocks.length; i++) {
        final pieces = splitEdited(d.blocks[i].text, d.blocks[i].gap);
        expect(d.replace(i, [for (final p in pieces) p.block]).join(), s, reason: '$i of ${s.replaceAll('\n', r'\n')}');
      }
    }
    final d = splitBlocks('keep\n\nedit me\n\nkeep too\n');
    final out = d.replace(1, [for (final p in splitEdited('edited', d.blocks[1].gap)) p.block]).join();
    expect(out, 'keep\n\nedited\n\nkeep too\n');
  });

  test('a blank line typed into a block splits it; the caret piece is found by start offset', () {
    final p = splitEdited('first\n\nsecond', '\n\n');
    expect(p.map((x) => x.block.text), ['first', 'second']);
    expect(p.map((x) => x.start), [0, 7]);
    expect(p.last.block.gap, '\n\n'); // the last piece closes the slot
    final trailing = splitEdited('first\n\n', '\n');
    expect(trailing.map((x) => x.block.text), ['first', '']);
    expect(trailing.last.start, 7);
    final lead = splitEdited('\n\nbody', '');
    expect(lead.map((x) => x.block.text), ['', 'body']);
  });

  test('a single newline is not a split, and stray newlines are kept as typed', () {
    expect(splitEdited('a\n', '\n\n').single.block.text, 'a\n');
    expect(splitEdited('\na', '').single.block.text, '\na');
    expect(splitEdited('```\na\n\nb\n```', '').single.block.text, '```\na\n\nb\n```');
  });

  test('removing the last block hands its gap to the one before', () {
    final d = splitBlocks('a\n\nb\n');
    expect(d.remove(1).join(), 'a\n');
    expect(d.remove(0).join(), 'b\n');
  });

  group('block operations (moving, copying, inserting): untouched text stays byte for byte', () {
    const body = '# T\n\nA\n\n\nB\n\nC\n';

    test('the Markdown of a range, with the spacing between its blocks', () {
      final d = splitBlocks(body);
      expect(d.textOf(1, 2), 'A\n\n\nB');
      expect(d.textOf(3, 3), 'C');
    });

    test('removing a range; removing the end hands the document\'s closing whitespace back', () {
      final d = splitBlocks(body);
      expect(d.removeRange(1, 2).join(), '# T\n\nC\n');
      expect(d.removeRange(2, 3).join(), '# T\n\nA\n');
    });

    test('inserting after a block: blank lines between, the document\'s end unchanged', () {
      final d = splitBlocks(body);
      expect(d.insertAfter(0, ['X', 'Y']).join(), '# T\n\nX\n\nY\n\nA\n\n\nB\n\nC\n');
      expect(d.insertAfter(3, ['Z']).join(), '# T\n\nA\n\n\nB\n\nC\n\nZ\n');
      expect(d.insertAfter(-1, ['Top']).join(), 'Top\n\n# T\n\nA\n\n\nB\n\nC\n');
      expect(splitBlocks('').insertAfter(-1, ['Only']).join(), 'Only');
    });

    test('moving blocks: the text moves, the spacing stays in place', () {
      final d = splitBlocks(body);
      expect(d.moveRange(3, 3, 1).join(), '# T\n\nC\n\n\nA\n\nB\n');
      expect(d.moveRange(1, 2, 2).join(), '# T\n\nC\n\n\nA\n\nB\n');
      expect(d.moveRange(0, 0, 3).join(), 'A\n\nB\n\n\nC\n\n# T\n');
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/common/text_diff.dart';

/// The diff as `  same`, `- removed`, `+ added` lines.
List<String> show(String a, String b) => [
  for (final l in diffLines(a, b))
    '${switch (l.op) {
      DiffOp.same => ' ',
      DiffOp.added => '+',
      DiffOp.removed => '-',
    }} ${l.text}',
];

void main() {
  test('the same text is all the same', () {
    expect(show('a\nb', 'a\nb'), ['  a', '  b']);
  });

  test('a changed line is removed then added; the rest lines up', () {
    expect(show('# T\n\nold line\n\nend', '# T\n\nnew line\n\nend'), [
      '  # T',
      '  ',
      '- old line',
      '+ new line',
      '  ',
      '  end',
    ]);
  });

  test('lines added and removed anywhere', () {
    expect(show('a\nb\nc', 'b\nc\nd'), ['- a', '  b', '  c', '+ d']);
    expect(show('', 'x'), ['- ', '+ x']);
    expect(show('a\nb\nc\nd', 'a\nx\nc\nd\ne'), ['  a', '- b', '+ x', '  c', '  d', '+ e']);
  });

  test('applying the diff gives back both texts', () {
    const a = 'one\ntwo\nthree\nfour\nfive', b = 'zero\none\nthree\nfour\n4.5\nfive';
    final d = diffLines(a, b);
    expect(d.where((l) => l.op != DiffOp.added).map((l) => l.text).join('\n'), a);
    expect(d.where((l) => l.op != DiffOp.removed).map((l) => l.text).join('\n'), b);
  });
}

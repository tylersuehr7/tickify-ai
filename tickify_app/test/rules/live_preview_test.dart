import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/document_editor/live_preview.dart';

/// The text of every run with [flag], in order.
List<String> marked(String text, int flag) => [
  for (final r in styleRuns(text))
    if (r.flags & flag != 0) text.substring(r.start, r.end),
];

void main() {
  test('runs cover the text end to end, in order', () {
    const text = '# Title\n\nSome **bold** and `code`.';
    final runs = styleRuns(text);
    expect(runs.first.start, 0);
    expect(runs.last.end, text.length);
    for (var k = 1; k < runs.length; k++) {
      expect(runs[k].start, runs[k - 1].end);
    }
  });

  test('headings are sized by level, their # dimmed', () {
    final runs = styleRuns('## Goals');
    expect(runs.every((r) => r.heading == 2), isTrue);
    expect(marked('## Goals', Mark.marker), ['## ']);
  });

  test('bold, italic, strike and code, markers dimmed', () {
    const t = 'a **b** *c* _d_ ~~e~~ `f`';
    expect(marked(t, Mark.bold).join(), '**b**');
    expect(marked(t, Mark.italic).join(), '*c*_d_');
    expect(marked(t, Mark.strike).join(), '~~e~~');
    expect(marked(t, Mark.code).join(), '`f`');
    expect(marked(t, Mark.marker), ['**', '**', '*', '*', '_', '_', '~~', '~~', '`', '`']);
  });

  test('nothing inside code reads as emphasis; snake_case is not italic', () {
    expect(marked('`**not bold**`', Mark.bold), isEmpty);
    expect(marked('a snake_case_name here', Mark.italic), isEmpty);
    expect(marked('**bold** only', Mark.italic), isEmpty);
  });

  test('links: the text is a link, the syntax and URL dimmed; wikilinks too', () {
    const t = 'see [docs](https://x.y) and [[ORB-007 Parser]]';
    expect(marked(t, Mark.link), ['docs', 'ORB-007 Parser']);
    expect(marked(t, Mark.url).join(), '](https://x.y)');
  });

  test('list bullets and checkboxes stand out; a checked task\'s text is done', () {
    const t = '- [x] shipped\n- [ ] next\n1. first';
    expect(marked(t, Mark.bullet), ['-', '[x]', '-', '[ ]', '1.']);
    expect(marked(t, Mark.done), ['shipped']);
  });

  test('quotes and fenced code', () {
    expect(marked('> said', Mark.quote), ['said']);
    expect(marked('```dart\nvar x = **1**;\n```', Mark.codeBlock).join('\n'), '```dart\nvar x = **1**;\n```');
    expect(marked('```dart\nvar x = **1**;\n```', Mark.bold), isEmpty);
  });
}

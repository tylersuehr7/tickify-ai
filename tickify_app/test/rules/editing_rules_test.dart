import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/document_editor/editing_rules.dart';

/// [text] with `|` marking the caret (or `[` and `]` a selection), as a value; and back.
TextEditingValue v(String text) {
  if (text.contains('|')) {
    final at = text.indexOf('|');
    return TextEditingValue(
      text: text.replaceFirst('|', ''),
      selection: TextSelection.collapsed(offset: at),
    );
  }
  final a = text.indexOf('['), b = text.indexOf(']') - 1;
  return TextEditingValue(
    text: text.replaceFirst('[', '').replaceFirst(']', ''),
    selection: TextSelection(baseOffset: a, extentOffset: b),
  );
}

String show(TextEditingValue? x) {
  if (x == null) return 'null';
  final s = x.selection;
  if (s.isCollapsed) return x.text.replaceRange(s.baseOffset, s.baseOffset, '|');
  return x.text.replaceRange(s.end, s.end, ']').replaceRange(s.start, s.start, '[');
}

void main() {
  group('Enter', () {
    test('continues bullets, numbers, tasks and quotes', () {
      expect(show(continueOnEnter(v('- one|'))), '- one\n- |');
      expect(show(continueOnEnter(v('  * nested|'))), '  * nested\n  * |');
      expect(show(continueOnEnter(v('9. nine|'))), '9. nine\n10. |');
      expect(show(continueOnEnter(v('1) one|'))), '1) one\n2) |');
      expect(show(continueOnEnter(v('- [x] done|'))), '- [x] done\n- [ ] |');
      expect(show(continueOnEnter(v('> quoted|'))), '> quoted\n> |');
    });

    test('splits an item at the caret', () {
      expect(show(continueOnEnter(v('- one| two'))), '- one\n- | two');
    });

    test('an empty item ends the list: on the last line a blank line follows, so a new block starts', () {
      expect(show(continueOnEnter(v('- one\n- |'))), '- one\n\n|');
      expect(show(continueOnEnter(v('- one\n- |\n- three'))), '- one\n|- three');
    });

    test('does nothing outside lists, or with the caret in the marker', () {
      expect(continueOnEnter(v('plain|')), isNull);
      expect(continueOnEnter(v('-| one')), isNull);
    });
  });

  group('Tab', () {
    test('nests an item under the one above, by that item\'s marker width', () {
      expect(show(indentItems(v('- a\n- b|'), outdent: false)), '- a\n  - b|');
      expect(show(indentItems(v('1. a\n- b|'), outdent: false)), '1. a\n   - b|');
    });

    test('Shift+Tab moves it back out to its parent\'s level', () {
      expect(show(indentItems(v('- a\n  - b|'), outdent: true)), '- a\n- b|');
      expect(show(indentItems(v('1. a\n   - b|'), outdent: true)), '1. a\n- b|');
    });

    test('moves every selected item; lines that are not items stay', () {
      expect(show(indentItems(v('- a\n[- b\n- c]'), outdent: false)), '- a\n  [- b\n  - c]');
      expect(indentItems(v('plain|'), outdent: false), isNull);
    });
  });

  group('formatting', () {
    test('wraps the selection, and unwraps it again', () {
      expect(show(wrapSelection(v('a [word] b'), '**')), 'a **[word]** b');
      expect(show(wrapSelection(v('a **[word]** b'), '**')), 'a [word] b');
      expect(show(wrapSelection(v('a [**word**] b'), '**')), 'a [word] b');
      expect(show(wrapSelection(v('x|'), '`')), 'x`|`');
    });

    test('⌘K makes a link: the selection is its text, the caret goes where the URL goes', () {
      expect(show(insertLink(v('see [docs] here'))), 'see [docs](|) here');
      expect(show(insertLink(v('see |'))), 'see [|]()');
    });

    test('pasting a URL over selected text links it', () {
      expect(show(pasteAsLink(v('read [this]'), 'https://example.com')), 'read [this](https://example.com)|');
      expect(pasteAsLink(v('read [this]'), 'not a url'), isNull);
      expect(pasteAsLink(v('read|'), 'https://example.com'), isNull);
    });

    test('typing [[ closes it', () {
      expect(show(closeWikilink(v('see [|'), v('see [[|'))), 'see [[|]]');
      expect(closeWikilink(v('see [|]]'), v('see [[|]]')), isNull); // already closed
      expect(closeWikilink(v('see |'), v('see [|')), isNull);
    });
  });

  group('menus', () {
    test('a / at the start of a line or after a space opens the command menu', () {
      expect(slashQuery(v('/head|')), (start: 0, query: 'head'));
      expect(slashQuery(v('text /|')), (start: 5, query: ''));
      expect(slashQuery(v('and/or|')), isNull);
      expect(slashQuery(v('/ space|')), isNull);
    });

    test('[[ opens the link menu with what is typed after it', () {
      expect(wikilinkQuery(v('see [[ORB|]]')), (start: 6, query: 'ORB'));
      expect(wikilinkQuery(v('see [[done]] |')), isNull);
      expect(show(completeWikilink(v('see [[ORB|]] after'), 6, '[[ORB-007 Parser]]')), 'see [[ORB-007 Parser]]| after');
    });
  });

  group('/ commands', () {
    test('a line prefix replaces whatever marker the line had', () {
      expect(show(applySlash(v('Title /h1|'), 6, const LinePrefix('# '))), '# Title |');
      expect(show(applySlash(v('# Title /|'), 8, const LinePrefix('- [ ] '))), '- [ ] Title |');
      expect(show(applySlash(v('- item /text|'), 7, const LinePrefix(''))), 'item |');
    });

    test('a block of its own replaces an empty line, or goes after the line, with blank lines around it', () {
      expect(show(applySlash(v('/code|'), 0, const InsertBlock('```\n\n```', 4))), '```\n|\n```');
      expect(show(applySlash(v('Para /code|'), 5, const InsertBlock('```\n\n```', 4))), 'Para \n\n```\n|\n```');
      expect(show(applySlash(v('/div|'), 0, const InsertBlock('---', 3, thenParagraph: true))), '---\n\n|');
    });

    test('text goes in at the caret', () {
      expect(show(applySlash(v('see /link|'), 4, const InsertText('[[]]', 2))), 'see [[|]]');
    });
  });

  test('a task is ticked and unticked by its place in the block', () {
    expect(toggleTask('- [ ] a\n- [x] b', 0), '- [x] a\n- [x] b');
    expect(toggleTask('- [ ] a\n- [x] b', 1), '- [ ] a\n- [ ] b');
    expect(toggleTask('- [ ] a', 3), '- [ ] a');
  });

  test('a blank body is empty or just a heading', () {
    expect(isBlankBody(''), isTrue);
    expect(isBlankBody('\n# Title\n'), isTrue);
    expect(isBlankBody('# Title\n\nText'), isFalse);
  });

  test('the outline: headings under the title, in order, as they read', () {
    const blocks = [
      '# Launch plan',
      'Intro.',
      '## Goals',
      '### The **beta** for `ten` teams',
      '- not a heading',
      '## [[Risks|What could go wrong]] ##',
      '```\n# not a heading either\n```',
      '#### See [the spec](http://x)',
      '##   ',
    ];
    final all = List.generate(blocks.length, (i) => i);
    expect(outlineOf(blocks, all, titleBlock: 0), [
      (block: 2, level: 2, text: 'Goals'),
      (block: 3, level: 3, text: 'The beta for ten teams'),
      (block: 5, level: 2, text: 'What could go wrong'),
      (block: 7, level: 4, text: 'See the spec'),
    ]);
    // With no title, the first heading is in it; blocks out of sight (folded) are not.
    expect(outlineOf(blocks, [0, 2, 5]).map((e) => e.text), ['Launch plan', 'Goals', 'What could go wrong']);
  });

  test('plain text: marks dropped, links as their words', () {
    expect(plainText('**Bold** and _it_ and ~~gone~~'), 'Bold and it and gone');
    expect(plainText('[[Vision]] · [[Plan#Goals|the plan]] · ![[pic.png]]'), 'Vision · the plan · pic.png');
    expect(plainText('snake_case_name stays'), 'snake_case_name stays');
  });

  test('the current outline entry: the last heading scrolled up to the top', () {
    expect(currentOutlineEntry([]), isNull);
    expect(currentOutlineEntry([200, 600]), isNull); // above the first heading
    expect(currentOutlineEntry([40, 600]), 0);
    expect(currentOutlineEntry([-900, -300, 90, 700]), 2);
    // At the end of the page the last sections cannot reach the top: the last heading on screen is the one.
    expect(currentOutlineEntry([-900, 220, 500], atEnd: true, viewHeight: 800), 2);
    expect(currentOutlineEntry([-900, 220, 900], atEnd: true, viewHeight: 800), 1);
  });
}

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

/// `Board.base` texts (F-32): view names, the issues folder, and the line edits that keep everything else.
void main() {
  const board = '''
filters:
  and:
    - file.inFolder("Team/Projects/P-T-001 Old \\"x\\"/Issues")
formulas:
  priority_name: if(priority == 1, "Urgent", "None")
views:
  - type: table
    name: Active
  - name: "M1"
    type: table

  - type: cards
    name: 'M 2'
    order:
      - name
# a comment
''';

  test('view names: plain, quoted, name-first; not nested keys', () {
    expect(boardViewNames(board), {'Active', 'M1', 'M 2'});
    expect(boardViewNames('filters:\n  and: []\n'), isEmpty);
  });

  test('the issues folder and its line, unescaped; set it back escaped', () {
    expect(boardIssuesFolder(board), (folder: 'Team/Projects/P-T-001 Old "x"/Issues', line: 2));
    final moved = setBoardIssuesFolder(board, 'Team/Projects/P-T-001 New/Issues');
    expect(moved, board.replaceFirst(r'P-T-001 Old \"x\"/Issues', 'P-T-001 New/Issues'));
    expect(setBoardIssuesFolder('views: []\n', 'X'), 'views: []\n');
  });

  test('a view goes after the last one, before trailing blank lines and the next key, with the priority column', () {
    final out = addBoardView('views:\n  - type: table\n    name: M1\n\nfilters:\n  and: []\n', 'M2');
    expect(out, startsWith('views:\n  - type: table\n    name: M1\n  - type: table\n    name: M2\n'));
    expect(out, endsWith('        direction: ASC\n\nfilters:\n  and: []\n'));
    expect(addBoardView(board, 'M3'), contains('      - formula.priority_name\n'));
    expect(boardViewNames(addBoardView(board, 'M3')), {'Active', 'M1', 'M 2', 'M3'});
  });

  test('a board with no views, or views: [], gets a views list; CRLF stays CRLF; items keep their indent', () {
    expect(addBoardView('filters: {}', 'M1'), startsWith('filters: {}\nviews:\n  - type: table\n    name: M1\n'));
    expect(addBoardView('views: []\n', 'M1'), startsWith('views:\n  - type: table\n'));
    final crlf = addBoardView('views:\r\n  - name: A\r\n', 'M1');
    expect(crlf.split('\r\n').length, crlf.split('\n').length);
    expect(addBoardView('views:\n- name: A\n', 'M1'), startsWith('views:\n- name: A\n- type: table\n  name: M1\n'));
  });
}

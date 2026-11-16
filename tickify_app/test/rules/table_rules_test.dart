import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/document_editor/table_rules.dart';

void main() {
  const table = '| Name | Owner |\n|:-----|------:|\n| Parser   | Tyler |\n| Writer | Ada |';

  test('a table is a header, a delimiter row and body rows', () {
    expect(isTable(table), isTrue);
    expect(isTable('| just a pipe |'), isFalse);
    expect(isTable('Name | Owner\n--- | ---'), isTrue);
  });

  test('rows of cells, trimmed, escaped pipes kept in their cell', () {
    expect(tableRows(table), [
      ['Name', 'Owner'],
      ['Parser', 'Tyler'],
      ['Writer', 'Ada'],
    ]);
    expect(rowCells(r'| a \| b | c |'), [r'a \| b', 'c']);
  });

  test('setting a cell rewrites only its row', () {
    final out = setCell(table, 2, 1, 'Grace | Hopper');
    expect(out.split('\n')[3], r'| Writer | Grace \| Hopper |');
    expect(out.split('\n').take(3), table.split('\n').take(3)); // untouched, spacing and alignment included
    expect(setCell(table, 0, 0, 'Title').split('\n').first, '| Title | Owner |');
  });

  test('rows and columns are added and removed', () {
    expect(addRow(table).split('\n').last, '|  |  |');
    expect(addRow(table, after: 0).split('\n')[2], '|  |  |');
    final wider = addColumn(table);
    expect(tableRows(wider).first, ['Name', 'Owner', 'Column']);
    expect(wider.split('\n')[1], '|:-----|------: | --- |');
    expect(tableRows(removeRow(table, 1)).length, 2);
    expect(removeRow(table, 0), table);
  });

  test('a row goes above or below another; the header stays first and is never removed', () {
    // Above body row 2 (Writer) is after row 1; below the header is the first body row.
    expect(tableRows(addRow(table, after: 1))[2], ['', '']);
    expect(tableRows(addRow(table, after: 1))[3], ['Writer', 'Ada']);
    expect(tableRows(addRow(table, after: 0))[1], ['', '']);
    expect(tableRows(removeRow(table, 2)), [
      ['Name', 'Owner'],
      ['Parser', 'Tyler'],
    ]);
    // Only the removed row's line goes; the rest is as it was typed.
    expect(removeRow(table, 2).split('\n'), table.split('\n').take(3));
  });

  test('a column goes in at any place, its alignment with it; one is removed with its alignment', () {
    final left = addColumn(table, at: 0);
    expect(tableRows(left), [
      ['Column', 'Name', 'Owner'],
      ['', 'Parser', 'Tyler'],
      ['', 'Writer', 'Ada'],
    ]);
    expect(rowCells(left.split('\n')[1]), ['---', ':-----', '------:']);
    final middle = addColumn(table, at: 1);
    expect(tableRows(middle).first, ['Name', 'Column', 'Owner']);
    expect(rowCells(middle.split('\n')[1]), [':-----', '---', '------:']);
    expect(addColumn(table, at: 2), addColumn(table)); // at the end, as before

    final withoutName = removeColumn(table, 0);
    expect(tableRows(withoutName), [
      ['Owner'],
      ['Tyler'],
      ['Ada'],
    ]);
    expect(rowCells(withoutName.split('\n')[1]), ['------:']);
    expect(isTable(withoutName), isTrue);
    // The last column stays: a table needs one.
    expect(removeColumn(withoutName, 0), withoutName);
    // Escaped pipes stay in their cells.
    expect(tableRows(removeColumn('| a \\| b | c |\n| --- | --- |\n| 1 | 2 |', 1)), [
      [r'a \| b'],
      ['1'],
    ]);
  });

  group('column widths', () {
    const plain = '| Name | Notes |\n| --- | --- |\n| A | B |';

    test('set widths are a comment above the table: Markdown readers hide it; the table reads as before', () {
      final set = setTableWidths(plain, [30, 70.4]);
      expect(set, '<!-- column widths: 30% 70% -->\n$plain');
      expect(isTable(set), isTrue);
      expect(tableRows(set), tableRows(plain));
      expect(tableWidths(set), [30, 70]);
      expect(tableWidths(plain), isNull); // none: columns fit their content
      expect(setTableWidths(set, null), plain); // back to fitting their content
      expect(setTableWidths(set, [50, 50]).split('\n').first, '<!-- column widths: 50% 50% -->'); // replaced
      // As many as columns, or none at all.
      expect(tableWidths('<!-- column widths: 30% -->\n$plain'), isNull);
      expect(tableWidths('<!-- column widths: wide 70% -->\n$plain'), isNull);
    });

    test('editing a table with set widths keeps them; a new column gets the average, a removed one takes its own', () {
      final set = setTableWidths(plain, [20, 60]);
      expect(setCell(set, 1, 1, 'C').split('\n'), [
        '<!-- column widths: 20% 60% -->',
        ...setCell(plain, 1, 1, 'C').split('\n'),
      ]);
      expect(addRow(set).split('\n').first, '<!-- column widths: 20% 60% -->');
      expect(removeRow(set, 1).split('\n'), ['<!-- column widths: 20% 60% -->', '| Name | Notes |', '| --- | --- |']);
      expect(addColumn(set).split('\n').first, '<!-- column widths: 20% 60% 40% -->');
      expect(addColumn(set, at: 0).split('\n').first, '<!-- column widths: 40% 20% 60% -->');
      expect(tableRows(addColumn(set, at: 1)).first, ['Name', 'Column', 'Notes']);
      expect(removeColumn(set, 0).split('\n').first, '<!-- column widths: 60% -->');
      // Without widths, nothing is added.
      expect(addColumn(plain).startsWith('<!--'), isFalse);
    });

    test(
      'columns fit their content: all of it when it fits; else short ones keep theirs and long ones share the rest',
      () {
        expect(tableColumnWidths(natural: [100, 200], available: 600), [100, 200]);
        expect(tableColumnWidths(natural: [40, 50], available: 600), [72, 72]); // never narrower than the least
        // 600 wide: ID (80) and Owner (120) fit their share; the two long ones split the 400 left.
        expect(tableColumnWidths(natural: [80, 900, 120, 1400], available: 600), [80, 200, 120, 200]);
        // Too many columns for the minimum: each takes it, and the table scrolls.
        final tight = tableColumnWidths(natural: [500, 500, 500], available: 150);
        expect(tight, [72, 72, 72]);
      },
    );

    test('set widths are shares of the text width, at least the least; past 100% the table is wider than the page', () {
      expect(tableColumnWidths(natural: [10, 10], available: 500, percents: [20, 80]), [100, 400]);
      expect(tableColumnWidths(natural: [10, 10], available: 500, percents: [5, 150]), [72, 750]);
    });
  });
}

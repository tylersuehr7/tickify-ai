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
}

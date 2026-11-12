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
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/library/library_rules.dart';
import 'package:tickify_core/tickify_core.dart';

/// Which rows the Library shows.
void main() {
  final ws = buildWorkspace(
    {
      'README.md': '---\ntype: workspace\nformat: 1\ntitle: T\n---\n',
      '_Library/Index.md': '# Index\n',
      '_Library/Notes/Plan.md': '# Plan\n',
      '_Library/Notes/Deep/Old.md': '# Old\n',
    },
    folders: {'_Library/Empty'},
  );
  final tree = libraryTree(ws);
  List<String> show(Set<String> open, {LibraryDraft? draft}) => [
    for (final r in libraryRows(tree, open, draft: draft))
      switch (r) {
        EntryRow(:final entry, :final open) =>
          '${'  ' * r.depth}${entry.name}${entry.folder ? (open ? ' v' : ' >') : ''}',
        DraftRow(:final draft) => '${'  ' * r.depth}[new ${draft.folder ? 'folder' : 'document'}]',
      },
  ];

  test('closed folders hide what is in them; open ones show it, a level in', () {
    expect(show({}), ['Empty >', 'Notes >', 'Index']);
    expect(show({'_Library/Notes'}), ['Empty >', 'Notes v', '  Deep >', '  Plan', 'Index']);
    expect(show({'_Library/Notes', '_Library/Notes/Deep'}), [
      'Empty >',
      'Notes v',
      '  Deep v',
      '    Old',
      '  Plan',
      'Index',
    ]);
  });

  test('a new document or folder is named first in its folder, which opens for it', () {
    expect(show({}, draft: const LibraryDraft('_Library', folder: true)), [
      '[new folder]',
      'Empty >',
      'Notes >',
      'Index',
    ]);
    expect(show({}, draft: const LibraryDraft('_Library/Notes', folder: false)), [
      'Empty >',
      'Notes v',
      '  [new document]',
      '  Deep >',
      '  Plan',
      'Index',
    ]);
  });

  test('counts and renames', () {
    expect(documentCount(tree), 3);
    expect(documentCount(tree.children[1]), 2); // Notes, Deep included
    expect(
      renamedOpen({'_Library/Notes', '_Library/Notes/Deep', '_Library/Empty'}, '_Library/Notes', '_Library/Plans'),
      {'_Library/Plans', '_Library/Plans/Deep', '_Library/Empty'},
    );
  });

  test('where a drop is allowed: anywhere new, never into itself or below itself', () {
    expect(canMoveInto('_Library/Notes/Plan.md', '_Library'), isTrue);
    expect(canMoveInto('_Library/Notes/Plan.md', '_Library/Notes'), isFalse); // already there
    expect(canMoveInto('_Library/Notes', '_Library/Archive'), isTrue);
    expect(canMoveInto('_Library/Notes', '_Library/Notes'), isFalse);
    expect(canMoveInto('_Library/Notes', '_Library/Notes/Deep'), isFalse);
    expect(canMoveInto('_Library/Notes', '_Library/Notes2'), isTrue); // a name that only starts the same
    expect(canMoveInto('_Library/Index.md', '_Library'), isFalse);
  });
}

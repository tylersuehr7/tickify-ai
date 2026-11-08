import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/state/search.dart';
import 'package:tickify_core/tickify_core.dart';

import 'controller_test.dart' show copyFixture;

void main() {
  late String ws;
  late Directory support;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_search_');
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    support.deleteSync(recursive: true);
  });

  test('indexes issues, milestones, READMEs and docs; prefix words; incremental and pruned', () async {
    var w = await loadWorkspace(LocalFs(ws));
    final idx = SearchIndex('${support.path}/cache.sqlite');
    await idx.sync(w);
    List<String> hits(String q) => [for (final h in idx.search(q)) '${h.kind.name}:${h.path.split('/').last}'];

    expect(hits('frontmatter writer'), contains('issue:ORB-011 Frontmatter writer.md'));
    expect(hits('foundations milestone'), contains('milestone:M0 Foundations.md'));
    expect(hits('writ'), contains('issue:ORB-011 Frontmatter writer.md')); // prefix
    expect(hits('"; DROP TABLE'), isA<List<String>>()); // quotes are escaped, not syntax
    expect(idx.search('frontmatter writer').first.snippet, contains('\u0001'));
    final kinds = {for (final h in idx.search('Engine')) h.kind};
    expect(kinds, containsAll([NoteKind.projectReadme, NoteKind.milestone]));
    expect(hits('Design'), contains('document:Design.md'));

    // An edit re-indexes only that note; a removed note leaves the index.
    final path = w.issue('ORB-011')!.path;
    w = w.withText(path, w.notes[path]!.text.replaceFirst('# ORB-011', 'zanzibar\n\n# ORB-011'));
    await idx.sync(w);
    expect(hits('zanzibar'), ['issue:ORB-011 Frontmatter writer.md']);
    w = w.withText(path, null);
    await idx.sync(w);
    expect(hits('zanzibar'), isEmpty);

    // A new index over the same cache (an app restart) prunes notes deleted while it was closed.
    await idx.close();
    final p2 = w.issue('ORB-012')!.path;
    final idx2 = SearchIndex('${support.path}/cache.sqlite');
    await idx2.sync(w.withText(p2, null));
    expect([for (final h in idx2.search('body writer')) h.path], isNot(contains(p2)));
    await idx2.close();
  });
}

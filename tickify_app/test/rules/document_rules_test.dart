import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/common/markdown/note_body.dart';
import 'package:tickify_app/documents/document_rules.dart';
import 'package:tickify_app/shell/nav.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// Documents and note bodies.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  test('a new document goes to the project\'s Library from its pages, else the team\'s', () {
    final p = ws.project('P-ORB-001')!;
    expect(defaultDocumentFolder(ws, const ProjectTarget('P-ORB-001')), '${p.folder}/_Library');
    expect(defaultDocumentFolder(ws, const IssueTarget('ORB-007')), '${p.folder}/_Library');
    expect(defaultDocumentFolder(ws, DocTarget('${p.folder}/Resources/Old.md')), '${p.folder}/_Library'); // an old one
    expect(defaultDocumentFolder(ws, const TriageTarget('ORB')), 'Orbit/_Library');
    expect(defaultDocumentFolder(ws, const LibraryTarget('HAR')), 'Harbor/_Library');
    expect(defaultDocumentFolder(ws, const LibraryTarget()), '_Library');
    expect(defaultDocumentFolder(ws, const DocTarget('Orbit/_Library/Vision.md')), 'Orbit/_Library');
    expect(defaultDocumentFolder(ws, const SettingsTarget()), isNotNull); // the first team's
  });

  test('a note\'s body for reading leaves out the frontmatter, the H1, the header line and the Log', () {
    final body = noteBody(ws.issue('ORB-007')!.note);
    expect(body, startsWith('Free prose'));
    expect(body, contains('## Why'));
    expect(body, isNot(contains('# ORB-007 Lint')));
    expect(body, isNot(contains('**Milestone:**')));
    expect(body, isNot(contains('- 2026-11-04: created.'))); // the Log (a fenced example of one stays: it is prose)
    expect(body, isNot(contains('id: ORB-007')));
  });
}

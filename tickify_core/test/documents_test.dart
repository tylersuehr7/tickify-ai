import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Documents with a status (F-39): a team's or the workspace's `document_statuses`; the final ones are read-only and can get a
/// new version, which keeps the plain name while the one it supersedes is renamed `<name> <version>`.
void main() {
  editGoldens('documents');

  const readme = '---\ntype: workspace\nformat: 1\ntitle: Test\n---\n\n# Test\n';
  String team([String extra = '']) =>
      '---\ntype: team\nkey: ORB\nname: Orbit\nformat: 1\nstatuses: [Todo, Done]\n${extra}members: [Tyler]\n---\n';

  test('a team without the keys has Draft, Rejected, Approved; the last two are final', () {
    final ws = buildWorkspace({'README.md': readme, 'Orbit/README.md': team()});
    final t = ws.team('ORB')!;
    expect(t.documentStatuses, ['Draft', 'Rejected', 'Approved']);
    expect(t.documentFinalStatuses, ['Rejected', 'Approved']);
    expect(statusesOf(t, StatusKind.document), t.documentStatuses);
  });

  test('without document_final_statuses, the final ones are the defaults the team still has', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Orbit/README.md': team('document_statuses: [Proposed, Accepted, Rejected]\n'),
    });
    expect(ws.team('ORB')!.documentFinalStatuses, ['Rejected']);
    final custom = buildWorkspace({
      'README.md': readme,
      'Orbit/README.md': team('document_statuses: [Proposed, Accepted]\ndocument_final_statuses: [Accepted]\n'),
    });
    expect(custom.team('ORB')!.documentFinalStatuses, ['Accepted']);
  });

  test('a document is in its status, or its workflow\'s first: a team\'s, or the workspace\'s for its Library', () {
    final ws = buildWorkspace({
      'README.md': '---\ntype: workspace\nformat: 1\ndocument_statuses:\n  - Idea\n  - Kept\ndocument_final_statuses:\n  - Kept\n---\n',
      'Orbit/README.md': team(),
      'Orbit/_Library/Plan.md': '# Plan\n',
      'Orbit/_Library/Spec.md': '---\nstatus: Approved\n---\n\n# Spec\n',
      'Orbit/_Library/Odd.md': '---\nstatus: Shipped\n---\n\n# Odd\n',
      'Orbit/Resources/Old.md': '# Old\n', // kept there before teams had a Library: still the team's
      '_Library/Notes.md': '---\nstatus: Kept\n---\n\n# Notes\n',
      '_Library/Loose.md': '---\nstatus: Approved\n---\n\n# Loose\n',
      'Stray.md': '# Stray\n',
    });
    final t = ws.team('ORB')!;
    expect(documentStatus(teamDocumentWorkflow(t), ws.notes['Orbit/_Library/Plan.md']!), 'Draft');
    expect(isFinalDocument(ws, 'Orbit/_Library/Plan.md'), isFalse);
    expect(isFinalDocument(ws, 'Orbit/_Library/Spec.md'), isTrue);
    expect(isFinalDocument(ws, '_Library/Notes.md'), isTrue);
    expect(documentTeam(ws, ws.notes['_Library/Notes.md']!), isNull);
    expect(documentTeam(ws, ws.notes['Orbit/_Library/Plan.md']!), t);
    expect(documentWorkflow(ws, ws.notes['_Library/Notes.md']!)?.statuses, ['Idea', 'Kept']);
    expect(documentWorkflow(ws, ws.notes['Stray.md']!), isNull);
    expect(teamDocuments(ws, t).map((n) => n.path).toSet(), {
      'Orbit/_Library/Plan.md',
      'Orbit/_Library/Spec.md',
      'Orbit/_Library/Odd.md',
      'Orbit/Resources/Old.md',
    });
    expect(statusUseCounts(ws, t, StatusKind.document), {'Draft': 2, 'Approved': 1, 'Shipped': 1});
    // A status the workflow doesn't have is a problem.
    final problems = lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'document-status-unknown');
    expect(problems.map((p) => p.path), ['Orbit/_Library/Odd.md', '_Library/Loose.md']);
    expect(problems.first.line, 1);
    expect(problems.last.message, contains("the workspace's document statuses (Idea, Kept)"));
  });

  test('the workspace Library uses Draft, Rejected, Approved when its README names none', () {
    final ws = buildWorkspace({'README.md': readme, '_Library/A.md': '# A\n'});
    expect(ws.info.documentStatuses, defaultDocumentStatuses);
    expect(ws.info.documentFinalStatuses, ['Rejected', 'Approved']);
    expect(documentStatus(documentWorkflow(ws, ws.notes['_Library/A.md']!)!, ws.notes['_Library/A.md']!), 'Draft');
  });

  test('a team\'s documents still in Resources/ are a warning whose fix moves them into its Library', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Orbit/README.md': team(),
      'Orbit/Resources/A.md': '# A\n',
      'Orbit/Resources/Specs/B.md': '# B\n',
    });
    final p = lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'team-resources').single;
    expect(p.path, 'Orbit/Resources');
    expect(p.severity, Severity.warning);
    expect(p.message, startsWith('2 documents are in Orbit/Resources'));
    expect(p.fix, isA<MoveResourcesToLibrary>().having((e) => e.owner, 'owner', 'ORB'));
  });

  test('versions: X.Y, minor or major; a missing one is 1.0', () {
    expect(nextDocumentVersion('1.0', major: false), '1.1');
    expect(nextDocumentVersion('1.9', major: false), '1.10');
    expect(nextDocumentVersion('1.3', major: true), '2.0');
    expect(nextDocumentVersion('draft', major: false), isNull);
    expect(nextDocumentVersion('1', major: false), isNull);
    expect(
      documentVersion(
        buildWorkspace({'README.md': readme, 'Orbit/README.md': team(), 'Orbit/_Library/A.md': '# A\n'})
            .notes['Orbit/_Library/A.md']!,
      ),
      '1.0',
    );
  });

  test('what supersedes what: only a final, latest version can get a new one; lint finds bad versions and forks', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Orbit/README.md': team(),
      'Orbit/_Library/Spec 1.0.md': '---\nstatus: Approved\n---\n\n# Spec\n',
      'Orbit/_Library/Spec.md':
          '---\nstatus: Approved\nversion: "1.1"\nsupersedes: "[[Orbit/_Library/Spec 1.0|Spec 1.0]]"\n---\n\n# Spec\n',
      'Orbit/_Library/Fork.md': '---\nversion: "2.0"\nsupersedes: "[[Spec 1.0]]"\n---\n\n# Fork\n',
      'Orbit/_Library/Odd.md': '---\nversion: draft\n---\n\n# Odd\n',
      'Orbit/_Library/Draft.md': '# Draft\n',
    });
    expect(supersededPath(ws, ws.notes['Orbit/_Library/Spec.md']!), 'Orbit/_Library/Spec 1.0.md');
    expect(supersededDocuments(ws).keys, ['Orbit/_Library/Spec 1.0.md']);
    expect(canSupersede(ws, 'Orbit/_Library/Spec.md'), isTrue);
    expect(canSupersede(ws, 'Orbit/_Library/Spec 1.0.md'), isFalse); // superseded already
    expect(canSupersede(ws, 'Orbit/_Library/Draft.md'), isFalse); // not final
    final problems = lint(ws, now: DateTime(2026, 11, 12));
    expect(problems.where((p) => p.code == 'version-invalid').map((p) => p.path), ['Orbit/_Library/Odd.md']);
    expect(problems.where((p) => p.code == 'supersedes-twice'), hasLength(1));
  });
}

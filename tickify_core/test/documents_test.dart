import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Team documents (F-39): a status from the team's `document_statuses`; the final ones are read-only and can get a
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

  test('a team document is in its status, or the first one; the Library\'s documents have none', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Orbit/README.md': team(),
      'Orbit/Resources/Plan.md': '# Plan\n',
      'Orbit/Resources/Spec.md': '---\nstatus: Approved\n---\n\n# Spec\n',
      'Orbit/Resources/Odd.md': '---\nstatus: Shipped\n---\n\n# Odd\n',
      '_Library/Notes.md': '---\nstatus: Approved\n---\n\n# Notes\n',
    });
    final t = ws.team('ORB')!;
    expect(documentStatus(t, ws.notes['Orbit/Resources/Plan.md']!), 'Draft');
    expect(isFinalDocument(ws, 'Orbit/Resources/Plan.md'), isFalse);
    expect(isFinalDocument(ws, 'Orbit/Resources/Spec.md'), isTrue);
    expect(isFinalDocument(ws, '_Library/Notes.md'), isFalse);
    expect(documentTeam(ws, ws.notes['_Library/Notes.md']!), isNull);
    expect(teamDocuments(ws, t).map((n) => n.path).toSet(), {
      'Orbit/Resources/Plan.md',
      'Orbit/Resources/Spec.md',
      'Orbit/Resources/Odd.md',
    });
    expect(statusUseCounts(ws, t, StatusKind.document), {'Draft': 1, 'Approved': 1, 'Shipped': 1});
    // A status the team doesn't have is a problem.
    final problems = lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'document-status-unknown');
    expect(problems.map((p) => p.path), ['Orbit/Resources/Odd.md']);
    expect(problems.single.line, 1);
  });

  test('versions: X.Y, minor or major; a missing one is 1.0', () {
    expect(nextDocumentVersion('1.0', major: false), '1.1');
    expect(nextDocumentVersion('1.9', major: false), '1.10');
    expect(nextDocumentVersion('1.3', major: true), '2.0');
    expect(nextDocumentVersion('draft', major: false), isNull);
    expect(nextDocumentVersion('1', major: false), isNull);
    expect(
      documentVersion(
        buildWorkspace({'README.md': readme, 'Orbit/README.md': team(), 'Orbit/Resources/A.md': '# A\n'})
            .notes['Orbit/Resources/A.md']!,
      ),
      '1.0',
    );
  });

  test('what supersedes what: only a final, latest version can get a new one; lint finds bad versions and forks', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Orbit/README.md': team(),
      'Orbit/Resources/Spec 1.0.md': '---\nstatus: Approved\n---\n\n# Spec\n',
      'Orbit/Resources/Spec.md':
          '---\nstatus: Approved\nversion: "1.1"\nsupersedes: "[[Orbit/Resources/Spec 1.0|Spec 1.0]]"\n---\n\n# Spec\n',
      'Orbit/Resources/Fork.md': '---\nversion: "2.0"\nsupersedes: "[[Spec 1.0]]"\n---\n\n# Fork\n',
      'Orbit/Resources/Odd.md': '---\nversion: draft\n---\n\n# Odd\n',
      'Orbit/Resources/Draft.md': '# Draft\n',
    });
    expect(supersededPath(ws, ws.notes['Orbit/Resources/Spec.md']!), 'Orbit/Resources/Spec 1.0.md');
    expect(supersededDocuments(ws).keys, ['Orbit/Resources/Spec 1.0.md']);
    expect(canSupersede(ws, 'Orbit/Resources/Spec.md'), isTrue);
    expect(canSupersede(ws, 'Orbit/Resources/Spec 1.0.md'), isFalse); // superseded already
    expect(canSupersede(ws, 'Orbit/Resources/Draft.md'), isFalse); // not final
    final problems = lint(ws, now: DateTime(2026, 11, 12));
    expect(problems.where((p) => p.code == 'version-invalid').map((p) => p.path), ['Orbit/Resources/Odd.md']);
    expect(problems.where((p) => p.code == 'supersedes-twice'), hasLength(1));
  });
}

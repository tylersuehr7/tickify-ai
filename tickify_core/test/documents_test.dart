import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

/// Documents with a status (F-34): a pod's or the workspace's `document_statuses`; the final ones are read-only and can
/// get a
/// new version, which keeps the plain name while the one it supersedes is renamed `<name> <version>`.
void main() {
  editGoldens('documents');

  const readme = '---\ntype: workspace\nformat: 2\ntitle: Test\n---\n\n# Test\n';
  String pod([String extra = '']) =>
      '---\ntype: pod\nid: ORB\nname: Orbit\nformat: 2\nstatuses: [Todo, Done]\n${extra}members: [Tyler]\n---\n';

  test('a pod without the keys has Draft, Rejected, Approved; the last two are final', () {
    final ws = buildWorkspace({'README.md': readme, 'Pods/ORB/README.md': pod()});
    final t = ws.pod('ORB')!;
    expect(t.documentStatuses, ['Draft', 'Rejected', 'Approved']);
    expect(t.documentFinalStatuses, ['Rejected', 'Approved']);
    expect(statusesOf(t, StatusKind.document), t.documentStatuses);
  });

  test('without document_final_statuses, the final ones are the defaults the pod still has', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Pods/ORB/README.md': pod('document_statuses: [Proposed, Accepted, Rejected]\n'),
    });
    expect(ws.pod('ORB')!.documentFinalStatuses, ['Rejected']);
    final custom = buildWorkspace({
      'README.md': readme,
      'Pods/ORB/README.md': pod('document_statuses: [Proposed, Accepted]\ndocument_final_statuses: [Accepted]\n'),
    });
    expect(custom.pod('ORB')!.documentFinalStatuses, ['Accepted']);
  });

  test('a document is in its status, or its workflow\'s first: a pod\'s, or the workspace\'s for its Library', () {
    final ws = buildWorkspace({
      'README.md': '---\ntype: workspace\nformat: 2\ndocument_statuses:\n  - Idea\n  - Kept\ndocument_final_statuses:\n  - Kept\n---\n',
      'Pods/ORB/README.md': pod(),
      'Pods/ORB/Library/Plan.md': '# Plan\n',
      'Pods/ORB/Library/Spec.md': '---\nstatus: Approved\n---\n\n# Spec\n',
      'Pods/ORB/Library/Odd.md': '---\nstatus: Shipped\n---\n\n# Odd\n',
      'Library/Notes.md': '---\nstatus: Kept\n---\n\n# Notes\n',
      'Library/Loose.md': '---\nstatus: Approved\n---\n\n# Loose\n',
      'Stray.md': '# Stray\n',
    });
    final t = ws.pod('ORB')!;
    expect(documentStatus(podDocumentWorkflow(t), ws.notes['Pods/ORB/Library/Plan.md']!), 'Draft');
    expect(isFinalDocument(ws, 'Pods/ORB/Library/Plan.md'), isFalse);
    expect(isFinalDocument(ws, 'Pods/ORB/Library/Spec.md'), isTrue);
    expect(isFinalDocument(ws, 'Library/Notes.md'), isTrue);
    expect(documentPod(ws, ws.notes['Library/Notes.md']!), isNull);
    expect(documentPod(ws, ws.notes['Pods/ORB/Library/Plan.md']!), t);
    expect(documentWorkflow(ws, ws.notes['Library/Notes.md']!)?.statuses, ['Idea', 'Kept']);
    expect(documentWorkflow(ws, ws.notes['Stray.md']!), isNull);
    expect(podDocuments(ws, t).map((n) => n.path).toSet(), {
      'Pods/ORB/Library/Plan.md',
      'Pods/ORB/Library/Spec.md',
      'Pods/ORB/Library/Odd.md',
    });
    expect(statusUseCounts(ws, t, StatusKind.document), {'Draft': 1, 'Approved': 1, 'Shipped': 1});
    // A status the workflow doesn't have is a problem.
    final problems = lint(ws, now: DateTime(2026, 11, 12)).where((p) => p.code == 'document-status-unknown');
    expect(problems.map((p) => p.path), ['Library/Loose.md', 'Pods/ORB/Library/Odd.md']);
    expect(problems.last.line, 1);
    expect(problems.first.message, contains("the workspace's document statuses (Idea, Kept)"));
  });

  test('the workspace Library uses Draft, Rejected, Approved when its README names none', () {
    final ws = buildWorkspace({'README.md': readme, 'Library/A.md': '# A\n'});
    expect(ws.info.documentStatuses, defaultDocumentStatuses);
    expect(ws.info.documentFinalStatuses, ['Rejected', 'Approved']);
    expect(documentStatus(documentWorkflow(ws, ws.notes['Library/A.md']!)!, ws.notes['Library/A.md']!), 'Draft');
  });

  test('versions: X.Y, minor or major; a missing one is 1.0', () {
    expect(nextDocumentVersion('1.0', major: false), '1.1');
    expect(nextDocumentVersion('1.9', major: false), '1.10');
    expect(nextDocumentVersion('1.3', major: true), '2.0');
    expect(nextDocumentVersion('draft', major: false), isNull);
    expect(nextDocumentVersion('1', major: false), isNull);
    expect(
      documentVersion(
        buildWorkspace({'README.md': readme, 'Pods/ORB/README.md': pod(), 'Pods/ORB/Library/A.md': '# A\n'})
            .notes['Pods/ORB/Library/A.md']!,
      ),
      '1.0',
    );
  });

  test('what supersedes what: only a final, latest version can get a new one; lint finds bad versions and forks', () {
    final ws = buildWorkspace({
      'README.md': readme,
      'Pods/ORB/README.md': pod(),
      'Pods/ORB/Library/Spec 1.0.md': '---\nstatus: Approved\n---\n\n# Spec\n',
      'Pods/ORB/Library/Spec.md': '---\nstatus: Approved\nversion: "1.1"\nsupersedes: "[[Pods/ORB/Library/Spec 1.0|Spec 1.0]]"\n---\n\n# Spec\n',
      'Pods/ORB/Library/Fork.md': '---\nversion: "2.0"\nsupersedes: "[[Spec 1.0]]"\n---\n\n# Fork\n',
      'Pods/ORB/Library/Odd.md': '---\nversion: draft\n---\n\n# Odd\n',
      'Pods/ORB/Library/Draft.md': '# Draft\n',
    });
    expect(supersededPath(ws, ws.notes['Pods/ORB/Library/Spec.md']!), 'Pods/ORB/Library/Spec 1.0.md');
    expect(supersededDocuments(ws).keys, ['Pods/ORB/Library/Spec 1.0.md']);
    expect(canSupersede(ws, 'Pods/ORB/Library/Spec.md'), isTrue);
    expect(canSupersede(ws, 'Pods/ORB/Library/Spec 1.0.md'), isFalse); // superseded already
    expect(canSupersede(ws, 'Pods/ORB/Library/Draft.md'), isFalse); // not final
    final problems = lint(ws, now: DateTime(2026, 11, 12));
    expect(problems.where((p) => p.code == 'version-invalid').map((p) => p.path), ['Pods/ORB/Library/Odd.md']);
    expect(problems.where((p) => p.code == 'supersedes-twice'), hasLength(1));
  });
}

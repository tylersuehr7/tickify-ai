import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/edit_results.dart';
import 'package:tickify_core/tickify_core.dart';

/// What an edit's result tells a person.
void main() {
  test('edits read as short sentences', () {
    expect(describeEdit(const SetProperty('ORB-007', 'status', 'In Review')), 'status of ORB-007 → In Review');
    expect(describeEdit(const SetProperty('ORB-007', 'labels', ['a', 'b'])), 'labels of ORB-007 → a, b');
    expect(describeEdit(const SetTitle('ORB-007', 'Lint')), 'ORB-007 renamed to Lint');
    expect(describeEdit(const CreatePod('NEB', 'Nebula')), 'Created pod Nebula');
    expect(describeEdit(const Batch([SetProperty('a', 'k', 1), SetProperty('b', 'k', 1)])), '2 changes');
    expect(describeEdit(const InitWorkspace('X')), 'This folder is now a TickifyAI workspace');
  });

  test('once written, a new issue and an issue moved to another pod are named by the ID they got', () {
    const back = RestoreFiles([]);
    expect(
      describeApplied(
        const CreateIssue(noPodKey, 'Buy a domain'),
        const Plan([Create('Issues/NOPOD-003.md', '')], back),
      ),
      'Created NOPOD-003 Buy a domain',
    );
    const move = MoveIssue('ORB-008', toPod: 'HAR');
    expect(
      describeApplied(
        move,
        const Plan([
          Patch('Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md', '', ''),
          Move('Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md', 'Pods/HAR/Issues/HAR-011.md'),
        ], back),
      ),
      'ORB-008 moved: now HAR-011',
    );
    // Within its pod the ID stays, and so does what is said; as for any edit the plan adds nothing to.
    expect(
      describeApplied(
        move,
        const Plan([Move('Pods/ORB/Issues/ORB-008.md', 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-008.md')], back),
      ),
      'ORB-008 moved',
    );
    expect(describeApplied(const SetTitle('ORB-007', 'Lint'), const Plan([], back)), 'ORB-007 renamed to Lint');
    expect(describeEdit(const CreateIssue(noPodKey, 'Buy a domain')), 'Created "Buy a domain"');
    expect(describeEdit(const CreateIssue('ORB', 'Fix it')), 'Created "Fix it" in ORB');
  });

  test('values read as a person would say them', () {
    expect(showValue(null), 'empty');
    expect(showValue(<Object?>[]), 'empty');
    expect(showValue(['a', 'b']), 'a, b');
    expect(showValue(true), 'checked');
    expect(showValue(3), '3');
  });

  test('the ID of what an edit created comes from the path it wrote', () {
    final applied = Applied(
      Plan([Create('Pods/ORB/Projects/P-ORB-003 Billing/README.md', '')], const RestoreFiles([])),
      buildWorkspace(const {}),
    );
    expect(newIdFrom(applied, RegExp(r'/(P-[A-Z]+-\d+) [^/]*/README\.md$')), 'P-ORB-003');
    expect(newIdFrom(Rejected(const Problem('x', 'y', path: '')), RegExp('.')), '');
  });
}

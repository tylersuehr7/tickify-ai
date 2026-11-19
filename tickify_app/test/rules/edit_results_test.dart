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

import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final clock = Clock.fixed(DateTime.parse('2026-11-12T10:00:00-05:00'), offset: const Duration(hours: -5));

void main() {
  test('a create whose ID another writer takes between plan and write retries with the next ID', () async {
    final local = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
    final files = {for (final e in await local.list()) e.path: (await local.read(e.path))!};
    final fs = MemoryFs(files);
    const theirs = 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-021.md';
    var once = true;
    fs.beforeWrite = (path) {
      if (once) {
        once = false;
        fs.put(theirs, files['Pods/ORB/Projects/P-ORB-001/Issues/ORB-007.md']!.replaceAll('ORB-007', 'ORB-021'));
      }
    };
    final r = await apply(
      fs,
      buildWorkspace(files),
      const CreateIssue('ORB', 'Mine', project: 'P-ORB-001'),
      const Human('Tyler'),
      clock: clock,
    );
    expect(r, isA<Applied>());
    expect(
      (r as Applied).plan.changes.whereType<Create>().single.path,
      'Pods/ORB/Projects/P-ORB-001/Issues/ORB-022.md',
    );
    expect(await fs.read(theirs), isNotNull);
  });
}

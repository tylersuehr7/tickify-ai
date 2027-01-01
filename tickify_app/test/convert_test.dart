import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_app/data/workspace_repository.dart';

/// A format-1 workspace opens read-only and offers a conversion: into a copy beside it, which is then opened.
void main() {
  test('a v1 workspace is read-only, and convert() opens a writable v2 copy beside it', () async {
    final src = Directory('${Directory.current.path}/../fixtures/vault-v1');
    final parent = Directory.systemTemp.createTempSync('tks_app_convert_');
    final support = Directory.systemTemp.createTempSync('tks_app_support_');
    final v1 = '${parent.path}/vault';
    for (final f in src.listSync(recursive: true).whereType<File>()) {
      File('$v1/${f.path.substring(src.path.length + 1)}')
        ..parent.createSync(recursive: true)
        ..writeAsBytesSync(f.readAsBytesSync());
    }
    Map<String, String> snapshot() => {
      for (final f in Directory(v1).listSync(recursive: true).whereType<File>())
        f.path.substring(v1.length + 1): f.readAsBytesSync().join(','),
    };
    final before = snapshot();
    final c = WorkspaceRepository(supportDir: support.path)..lintDelay = const Duration(hours: 1);
    addTearDown(() async {
      await c.stopBackgroundWork();
      // The copy is beside the original, so removing the parent removes both.
      parent.deleteSync(recursive: true);
      support.deleteSync(recursive: true);
    });

    await c.open(v1);
    expect(c.error, isNull);
    expect(c.workspace!.info.format, 1);
    expect(c.workspace!.info.writable, isFalse);
    expect(c.workspace!.info.canConvert, isTrue);
    expect(c.workspace!.pods, isEmpty, reason: 'nothing is read as pods until it is converted');

    await c.convert();

    expect(c.error, isNull);
    expect(p.basename(c.root!), 'vault-v2');
    expect(Directory(c.root!).resolveSymbolicLinksSync(), Directory('$v1-v2').resolveSymbolicLinksSync());
    expect(c.workspace!.info.format, 2);
    expect(c.workspace!.info.writable, isTrue);
    expect(c.workspace!.info.canConvert, isFalse);
    expect(c.workspace!.pods.keys, unorderedEquals(['ORB', 'HAR']));
    expect(File('${c.root}/Pods/ORB/README.md').existsSync(), isTrue);
    expect(c.notice.value!.text, contains('Converted into vault-v2'));

    expect(File('$v1/Orbit/README.md').existsSync(), isTrue);
    expect(snapshot(), before, reason: 'the original is left exactly as it is');
  });
}

// The vault-v1 fixture, for tests: as files in a temp folder (the app reads real files), or as a parsed Workspace.
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

/// Copies the fixture vault to a new temp folder and returns its path. With [fixedName], the folder is
/// `<systemTemp>/<fixedName>` (replaced if there): for goldens, which draw the path and need it the same every run.
String copyFixture({String? fixedName}) {
  final src = Directory('${Directory.current.path}/../../fixtures/vault-v1');
  final Directory dst;
  if (fixedName == null) {
    dst = Directory.systemTemp.createTempSync('tks_app_ws_');
  } else {
    dst = Directory('${Directory.systemTemp.path}/$fixedName');
    if (dst.existsSync()) dst.deleteSync(recursive: true);
    dst.createSync();
  }
  for (final f in src.listSync(recursive: true).whereType<File>()) {
    File('${dst.path}/${f.path.substring(src.path.length + 1)}')
      ..parent.createSync(recursive: true)
      ..writeAsBytesSync(f.readAsBytesSync());
  }
  return dst.path;
}

/// The fixture vault parsed in memory (no files written): for rules that only read a [Workspace].
Future<Workspace> fixtureWorkspace() async {
  final fs = LocalFs('${Directory.current.path}/../../fixtures/vault-v1');
  return buildWorkspace({for (final e in await fs.list()) e.path: (await fs.read(e.path))!});
}

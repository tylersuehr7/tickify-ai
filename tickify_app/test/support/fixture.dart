// The vault-v2 fixture, for tests: as files in a temp folder (the app reads real files), or as a parsed Workspace.
import 'dart:io';
import 'dart:math';

import 'package:tickify_core/tickify_core.dart';

final _random = Random.secure();

/// The instant the fixture's documented lint problems are for (its two stale claims): tests that lint it fix their
/// clock here, as the core's lint tests do, so they say the same on any day.
final fixtureNow = DateTime.parse('2026-11-10T12:00:00-05:00');

/// A clock stopped at [fixtureNow], in the fixture's time zone: a test whose view draws a date, an age or a stale
/// claim gives its repository this one, or it fails the day the wall clock passes what the fixture expects.
final fixtureClock = Clock.fixed(fixtureNow, offset: const Duration(hours: -5));

/// Copies the fixture vault to a new temp folder and returns its path. With [fixedName], the folder is
/// `<systemTemp>/<fixedName>` (replaced if there): for goldens, which draw the path and need it the same every run.
String copyFixture({String? fixedName}) {
  final src = Directory('${Directory.current.path}/../fixtures/vault-v2');
  Directory dst;
  if (fixedName == null) {
    // Six hex digits, not `createTempSync`'s letters: a view of the whole workspace draws the folder's name in its
    // path bar, and the test font draws a `p` unlike other letters, so a golden over such a name fails now and then.
    do {
      final suffix = _random.nextInt(1 << 24).toRadixString(16).padLeft(6, '0');
      dst = Directory('${Directory.systemTemp.path}/tks_app_ws_$suffix');
    } while (dst.existsSync());
    dst.createSync();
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
  final fs = LocalFs('${Directory.current.path}/../fixtures/vault-v2');
  return buildWorkspace({for (final e in await fs.list()) e.path: (await fs.read(e.path))!});
}

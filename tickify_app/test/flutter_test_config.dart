// Runs before every test file here (flutter_test finds it by its name).
import 'dart:async';
import 'dart:io';

/// The temp folder of every test, the same on every computer. The system's own is named differently on each Mac, and
/// pages that draw the workspace's path would match their goldens only on the one they were made on. It is the real
/// path (`/tmp` is a link), as the app shows it.
const _temp = '/private/tmp/tickify_tests';

final class _FixedTemp extends IOOverrides {
  @override
  Directory getSystemTempDirectory() => Directory(_temp);
}

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  Directory(_temp).createSync(recursive: true);
  IOOverrides.global = _FixedTemp();
  await testMain();
}

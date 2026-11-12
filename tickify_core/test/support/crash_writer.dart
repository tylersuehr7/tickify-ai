// TAI-027 crash test child: writes a temp file, then "crashes" before the rename.
import 'dart:io';

import 'package:tickify_core/tickify_core.dart';

Future<void> main(List<String> args) async {
  final fs = LocalFs(args[0])..debugAfterTempWrite = () => exit(3);
  await fs.writeAtomic('T/Issues/T-001 A.md', 'NEW CONTENT\n');
}

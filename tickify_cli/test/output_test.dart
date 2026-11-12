import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

import 'support/run.dart';

/// Output goldens: each case's args.json is run against a copy of vault-v1; out.txt holds `exit <n>` and stdout.
void main() {
  late String ws;
  setUpAll(() => ws = fixtureCopy());
  tearDownAll(() => Directory(ws).deleteSync(recursive: true));
  final cases = Directory('test/goldens/cli').listSync().whereType<Directory>().toList()
    ..sort((a, b) => a.path.compareTo(b.path));
  for (final d in cases) {
    test(d.path.split('/').last, () async {
      final args = (jsonDecode(File('${d.path}/args.json').readAsStringSync()) as List).cast<String>();
      final r = await tickify(args, cwd: ws);
      final got = 'exit ${r.exit}\n${r.out}${r.err.isEmpty ? '' : '--- stderr\n${r.err}'}'.replaceAll(ws, '<ws>');
      final f = File('${d.path}/out.txt');
      if (Platform.environment['UPDATE_GOLDENS'] == '1') f.writeAsStringSync(got);
      expect(got, f.readAsStringSync());
    });
  }
}

// Golden tests (TDP TD-14): each case is a folder with before.md, edit.json and after.md (or "expect" in edit.json
// for a refusal). UPDATE_GOLDENS=1 writes after.md from the current output, for review.
import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// What a golden run produced: the new text, or a refusal code.
typedef GoldenOutcome = ({String? text, String? refusal});

/// The 0-based lines of [before] that [after] replaces, and the lines that replace them, as one contiguous region
/// (common prefix and suffix trimmed).
({int start, List<String> removed, List<String> added}) changedRegion(String before, String after) {
  final a = before.split('\n'), b = after.split('\n');
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var ea = a.length, eb = b.length;
  while (ea > start && eb > start && a[ea - 1] == b[eb - 1]) {
    ea--;
    eb--;
  }
  return (start: start, removed: a.sublist(start, ea), added: b.sublist(start, eb));
}

/// Runs every case under test/goldens/[name].
void goldens(String name, Future<GoldenOutcome> Function(String before, Map<String, Object?> edit) run) {
  final root = Directory('test/goldens/$name');
  final cases = root.listSync().whereType<Directory>().toList()..sort((a, b) => a.path.compareTo(b.path));
  group('goldens/$name', () {
    test('has cases', () => expect(cases, isNotEmpty));
    for (final dir in cases) {
      final id = dir.path.split('/').last;
      test(id, () async {
        final before = File('${dir.path}/before.md').readAsStringSync();
        final edit = jsonDecode(File('${dir.path}/edit.json').readAsStringSync()) as Map<String, Object?>;
        final out = await run(before, edit);
        final afterFile = File('${dir.path}/after.md');
        if (edit['expect'] != null) {
          expect(out.refusal, edit['expect']);
          expect(afterFile.existsSync(), isFalse, reason: 'a refusal has no after.md');
          return;
        }
        expect(out.refusal, isNull);
        if (Platform.environment['UPDATE_GOLDENS'] == '1') afterFile.writeAsStringSync(out.text!);
        expect(out.text, afterFile.readAsStringSync());
        final lines = edit['changes'];
        if (lines is List) {
          // Only the named lines (1-based, in before.md) may change.
          final r = changedRegion(before, out.text!);
          final touched = [for (var i = 0; i < r.removed.length; i++) r.start + i + 1];
          expect(touched.where((l) => !lines.contains(l)), isEmpty, reason: 'changed lines $touched, allowed $lines');
        }
      });
    }
  });
}

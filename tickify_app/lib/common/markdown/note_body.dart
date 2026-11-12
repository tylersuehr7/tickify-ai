/// Which part of a note is its body to read.
library;

import 'package:tickify_core/tickify_core.dart';

/// A note's body for reading: without the frontmatter, the H1, an issue's header line or a milestone's
/// `**Project:**` line, and the Log (shown as Activity).
String noteBody(Note n) {
  final lines = n.text.replaceAll('\r\n', '\n').split('\n');
  final skip = <int>{?n.h1Line, ?n.headerLine?.line};
  if (n.h1Line != null) {
    final k = lines.indexWhere((l) => l.trim().isNotEmpty, n.h1Line! + 1);
    if (k >= 0 && lines[k].startsWith('**Project:**')) skip.add(k);
  }
  final log = n.sections.where((s) => s.name == 'Log').firstOrNull;
  final logEnd = log == null ? null : n.sections.where((s) => s.line > log.line).firstOrNull?.line ?? lines.length;
  final start = n.frontmatterEnd == null ? 0 : n.frontmatterEnd! + 1;
  return [
    for (var k = start; k < lines.length; k++)
      if (!skip.contains(k) && (log == null || k < log.line || k >= logEnd!)) lines[k],
  ].join('\n').trim();
}

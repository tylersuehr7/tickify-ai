/// What the app shows of a milestone: its name, its two prose sections, whether it is late.
library;

import 'package:tickify_core/tickify_core.dart';

/// A milestone note's sections (format/v2.md F-27), in order.
const milestoneSectionNames = ['Description', 'Additional notes'];

/// What each section was called before format 2: read when a note has no section of the new name, never written.
const _olderNames = {'Description': 'Goal', 'Additional notes': 'Summary'};

/// The name after `M<n>`: "Writers" of "M1 Writers".
String milestoneName(Milestone m) => m.title.startsWith('${m.id} ') ? m.title.substring(m.id.length + 1) : m.title;

/// The text of section [heading] (one of [milestoneSectionNames]) in a milestone's [body], trimmed; empty when it has
/// none. A note from before format 2 is read too: its `Goal` is the Description, its `Summary` the Additional notes.
String milestoneSection(String body, String heading) {
  final sections = splitSections(body);
  for (final name in [heading, ?_olderNames[heading]]) {
    for (final (h, text) in sections) {
      if (h == name) return text.trim();
    }
  }
  return '';
}

/// [body] (what `noteBodyText` returns) with section [heading] holding [text], everything else as it was. An older
/// name's section (`Goal`, `Summary`) is renamed as it is written; a note without the section gets it: Description
/// before the other sections, Additional notes at the end.
String withMilestoneSection(String body, String heading, String text) {
  final lines = body.split('\n');
  final heads = _headings(lines);
  final content = text.trim().isEmpty ? const <String>[] : text.trim().split('\n');
  final section = ['## $heading', ...content];
  var at = heads.indexWhere((h) => h.name == heading);
  if (at < 0) at = heads.indexWhere((h) => h.name == _olderNames[heading]);
  if (at >= 0) {
    final end = at + 1 < heads.length ? heads[at + 1].line : lines.length;
    return [...lines.take(heads[at].line), ...section, '', if (end < lines.length) ...lines.skip(end)].join('\n');
  }
  if (heading == milestoneSectionNames.first && heads.isNotEmpty) {
    return [...lines.take(heads.first.line), ...section, '', ...lines.skip(heads.first.line)].join('\n');
  }
  var end = lines.length;
  while (end > 0 && lines[end - 1].trim().isEmpty) {
    end--;
  }
  return [...lines.take(end), if (end > 0) '', ...section, ''].join('\n');
}

/// Why [text] cannot be a section's text, if it cannot: a `#` or `##` heading in it would end the section.
String? sectionTextProblem(String text) {
  String? fence;
  for (final l in text.split('\n')) {
    final t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (l.startsWith('# ') || l.startsWith('## ')) {
      return 'A section cannot hold a # or ## heading: use ### or smaller';
    }
  }
  return null;
}

/// Whether a milestone is late: its [targetDate] (`YYYY-MM-DD`) is before [today] and its [status] is not a closed
/// one (Done, Canceled).
bool milestoneOverdue(String? targetDate, String status, String today) =>
    targetDate != null && targetDate.compareTo(today) < 0 && !const {'Done', 'Canceled'}.contains(status);

/// The `## ` headings of [lines] outside fenced blocks, as `splitSections` reads them.
List<({String name, int line})> _headings(List<String> lines) {
  final out = <({String name, int line})>[];
  String? fence;
  for (final (k, l) in lines.indexed) {
    final t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (l.startsWith('## ')) {
      out.add((name: l.substring(3).trim(), line: k));
    }
  }
  return out;
}

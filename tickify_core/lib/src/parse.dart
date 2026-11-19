import 'package:yaml/yaml.dart';

import 'note.dart';
import 'problem.dart';

final _logLine = RegExp(r'^- (\d{4}-\d{2}-\d{2})(?: \(([^,)]+)(?:, session ([^)]+))?\))?: (.*)$');
final _criterion = RegExp(r'^- \[([ xX])\] (.*)$');
final _wikilink = RegExp(r'!?\[\[([^\]]+)\]\]');
const _criteriaSections = {'Acceptance criteria', 'Exit criteria'};
const _sectionAliases = {'Tickets': 'Issues'}; // F-36

/// The name of a library folder (format/v1.md F-37): the workspace's own documents, in folders, at the top
/// (`_Library`); a team's in its folder (`<Team>/_Library`), a project's in its (`<Team>/Projects/<P>/_Library`).
const libraryFolder = '_Library';

/// The library [path] is in or is (`_Library`, `<Team>/_Library`, or a project's `<Team>/Projects/<P>/_Library`),
/// or null when it is in none (F-37).
String? libraryRootOf(String path) {
  if (path == libraryFolder || path.startsWith('$libraryFolder/')) return libraryFolder;
  final parts = path.split('/');
  if (parts.length < 2 || isReservedTopLevel(parts.first)) return null;
  if (parts[1] == libraryFolder) return '${parts.first}/$libraryFolder';
  if (parts.length >= 4 && parts[1] == 'Projects' && parts[3] == libraryFolder) {
    return parts.take(4).join('/');
  }
  return null;
}

/// Whether [path] is a library folder (the workspace's or a team's) or anything in it (F-37).
bool isLibraryPath(String path) => libraryRootOf(path) != null;

/// Whether [path] is a library itself: `_Library` or `<Team>/_Library` (F-37).
bool isLibraryRoot(String path) => libraryRootOf(path) == path;

/// Whether the top-level [name] is reserved for TickifyAI (F-5, F-37): it starts with `_`.
bool isReservedTopLevel(String name) => name.startsWith('_');

/// The [NoteKind] for [path] (format/v1.md F-3), before looking at `type:`.
NoteKind kindForPath(String path) {
  final parts = path.split('/');
  final name = parts.last;
  // Everything in a library is a document, whatever its name (F-37).
  if (parts.length > 1 && parts.first == libraryFolder) return NoteKind.document;
  if (parts.length > 2 && parts[1] == libraryFolder && !isReservedTopLevel(parts.first)) return NoteKind.document;
  if (parts.length > 4 && parts[1] == 'Projects' && parts[3] == libraryFolder) return NoteKind.document;
  if (name == 'Board.base') return NoteKind.board;
  if (parts.contains('Templates')) return NoteKind.template;
  if (parts.contains('Resources')) return NoteKind.document;
  if (parts.length == 1 && name == 'README.md') return NoteKind.workspaceReadme;
  if (parts.length == 2 && name == 'README.md' && !isReservedTopLevel(parts.first)) return NoteKind.teamReadme;
  if (parts.length == 3 && parts[1] == 'Triage') return NoteKind.issue;
  if (parts.length >= 4 && parts[1] == 'Projects') {
    if (parts.length == 4 && name == 'README.md') return NoteKind.projectReadme;
    if (parts.length == 5 && parts[3] == 'Issues') return NoteKind.issue;
    if (parts.length == 5 && parts[3] == 'Milestones') return NoteKind.milestone;
  }
  return NoteKind.document;
}

/// Reads one note (format/v1.md F-9…F-28 for single files). Pure; never throws: anything it can't understand becomes a
/// [Problem] on the result (TDP TD-3, TD-6). With [withBody] false only the frontmatter is read (scoped loads for
/// commands that need no criteria or Log, TAI-038).
Note parseNote(String path, String text, {bool withBody = true}) {
  final problems = <Problem>[];
  void problem(String code, String message, {int? line, Severity severity = Severity.error}) =>
      problems.add(Problem(code, message, path: path, line: line, severity: severity));

  var kind = kindForPath(path);
  final crlf = text.contains('\r\n');
  final finalNewline = text.endsWith('\n');
  var body = text.startsWith('﻿') ? text.substring(1) : text;
  if (finalNewline) body = body.substring(0, body.length - (body.endsWith('\r\n') ? 2 : 1));
  final lines = [for (final l in body.split('\n')) l.endsWith('\r') ? l.substring(0, l.length - 1) : l];

  final fields = <String, Field>{};
  int? fmEnd;
  var bodyStart = 0;
  if (kind != NoteKind.board && lines.isNotEmpty && lines.first == '---') {
    final end = lines.indexOf('---', 1);
    if (end < 0) {
      problem('frontmatter-unterminated', 'frontmatter opens with --- but never closes', line: 0);
    } else {
      fmEnd = end;
      bodyStart = end + 1;
      _readFrontmatter(lines.sublist(1, end).join('\n'), fields, problem);
    }
  }

  // Location gives the kind; `type:` must agree for READMEs (F-1, F-5, F-7). A README without the right type is a
  // plain document.
  final type = fields['type']?.value;
  if ((kind == NoteKind.workspaceReadme && type != 'workspace') ||
      (kind == NoteKind.teamReadme && type != 'team') ||
      (kind == NoteKind.projectReadme && type != 'project')) {
    kind = NoteKind.document;
  }
  // A team README in a folder whose name TickifyAI reserves (F-5) is a document, and says why it is not a team.
  final parts = path.split('/');
  if (type == 'team' && parts.length == 2 && parts.last == 'README.md' && isReservedTopLevel(parts.first)) {
    problem(
      'team-folder-reserved',
      'folders whose names start with _ are reserved for TickifyAI, so this is not read as a team; rename the folder',
      line: 0,
    );
  }

  String? h1;
  int? h1Line;
  HeaderLine? header;
  final sections = <Section>[];
  final criteria = <Criterion>[];
  final log = <LogEntry>[];
  final listLinks = <String>[];
  final quiet = kind == NoteKind.template || kind == NoteKind.board; // F-9: placeholders aren't problems
  if (kind != NoteKind.board && withBody) {
    String? section;
    String? fence; // the fence marker that opened the current block: ``` or ~~~ (F-25)
    var expectHeader = false;
    for (var i = bodyStart; i < lines.length; i++) {
      final l = lines[i];
      final t = l.trimLeft();
      if (fence != null) {
        if (t.startsWith(fence)) fence = null;
        continue;
      }
      if (t.startsWith('```') || t.startsWith('~~~')) {
        fence = t.substring(0, 3);
        continue;
      }
      if (expectHeader && l.trim().isNotEmpty) {
        expectHeader = false;
        if (l.startsWith('**Milestone:**') || l.startsWith('**Priority:**')) {
          header = _readHeader(i, l, problem);
          continue;
        }
      }
      if (h1 == null && sections.isEmpty && l.startsWith('# ')) {
        h1 = l.substring(2).trim();
        h1Line = i;
        expectHeader = true;
        continue;
      }
      if (l.startsWith('## ')) {
        final raw = l.substring(3).trim();
        final canonical = _sectionAliases[raw] ?? raw;
        sections.add(Section(canonical, i, alias: canonical != raw));
        section = canonical;
        continue;
      }
      if (section == null) continue;
      if (_criteriaSections.contains(section)) {
        final m = _criterion.firstMatch(l);
        if (m != null) {
          var end = i;
          final text = StringBuffer(m[2]!);
          while (end + 1 < lines.length &&
              lines[end + 1].startsWith(RegExp(r'\s')) &&
              lines[end + 1].trim().isNotEmpty) {
            end++;
            text.write('\n${lines[end].trim()}');
          }
          criteria.add(Criterion(m[1] != ' ', text.toString(), i, end, section));
          i = end;
        }
      } else if (section == 'Log' && l.startsWith('- ')) {
        final m = _logLine.firstMatch(l);
        if (m == null) {
          if (!quiet) problem('log-line-invalid', 'Log line does not match format/v1.md F-24', line: i);
        } else {
          log.add(LogEntry(m[1]!, m[2]?.trim(), m[3]?.trim(), m[4]!, i));
        }
      } else if (section == 'Issues') {
        for (final m in _wikilink.allMatches(l)) {
          listLinks.add(m[0]!);
        }
      }
    }
    if (fence != null && !quiet) {
      problem('fence-unclosed', 'a fenced code block never closes', severity: Severity.warning);
    }
  }

  return Note(
    path: path,
    text: text,
    kind: kind,
    fields: fields,
    frontmatterEnd: fmEnd,
    h1: h1,
    h1Line: h1Line,
    headerLine: header,
    sections: sections,
    criteria: criteria,
    log: log,
    listLinks: listLinks,
    crlf: crlf,
    finalNewline: finalNewline,
    problems: quiet ? const [] : problems,
  );
}

void _readFrontmatter(
  String yaml,
  Map<String, Field> fields,
  void Function(String code, String message, {int? line, Severity severity}) problem,
) {
  if (yaml.trim().isEmpty) return;
  // Fast path for the shapes TickifyAI writes (TAI-038); anything else goes to package:yaml.
  final fast = fastFrontmatter(yaml);
  if (fast != null) {
    fields.addAll(fast);
    return;
  }
  final YamlNode root;
  try {
    root = loadYamlNode(yaml);
  } on YamlException catch (e) {
    problem('yaml-invalid', e.message, line: (e.span?.start.line ?? 0) + 1);
    return;
  } catch (e) {
    problem('yaml-invalid', '$e', line: 1);
    return;
  }
  if (root is! YamlMap) {
    problem('frontmatter-not-map', 'frontmatter is not a set of key: value lines', line: 1);
    return;
  }
  for (final entry in root.nodes.entries) {
    final keyNode = entry.key as YamlNode;
    final key = '${keyNode.value}';
    final start = keyNode.span.start.line + 1;
    var end = entry.value.span.end.line + 1;
    // A block list's span ends at the start of the following line; pull it back to the last item.
    if (entry.value.span.end.column == 0 && end > start) end -= 1;
    var value = _plain(entry.value);
    // F-14: an unquoted [[link]] reads as a nested list. Recover the link and report it.
    if (_isUnquotedLink(value)) {
      value = _link(value);
      problem('yaml-unquoted-link', '$key: wikilink in YAML must be quoted', line: start, severity: Severity.warning);
    } else if (value is List && value.any(_isUnquotedLink)) {
      value = [for (final v in value) _isUnquotedLink(v) ? _link(v) : v];
      problem('yaml-unquoted-link', '$key: wikilink in YAML must be quoted', line: start, severity: Severity.warning);
    }
    fields[key] = Field(key, value, start, end);
  }
}

/// `[[x]]` unquoted reads as a one-item list holding a one-item list of text.
bool _isUnquotedLink(Object? v) =>
    v is List && v.length == 1 && v.first is List && (v.first as List).length == 1 && (v.first as List).first is String;

String _link(Object? v) => '[[${((v as List).first as List).first}]]';

Object? _plain(YamlNode n) {
  if (n is YamlMap) return {for (final e in n.nodes.entries) '${(e.key as YamlNode).value}': _plain(e.value)};
  if (n is YamlList) return [for (final v in n.nodes) _plain(v)];
  return n.value;
}

HeaderLine _readHeader(
  int line,
  String raw,
  void Function(String code, String message, {int? line, Severity severity}) problem,
) {
  String? milestone, priority, parent;
  var epic = false;
  for (final part in raw.split(' · ')) {
    final p = part.trim();
    if (p.startsWith('**Milestone:**')) {
      milestone = p.substring(14).trim();
    } else if (p.startsWith('**Priority:**')) {
      priority = p.substring(13).trim();
    } else if (p.startsWith('**Parent:**')) {
      parent = p.substring(11).trim();
    } else if (p == '**Epic**') {
      epic = true;
    } else {
      problem('header-line-part', 'unknown header line part "$p"', line: line, severity: Severity.warning);
    }
  }
  return HeaderLine(line, raw, milestone: milestone, priority: priority, parent: parent, epic: epic);
}

final _key = RegExp(r'^([A-Za-z_][A-Za-z0-9_-]*):(?: (.*))?$');
final _item = RegExp(r'^ +- (.*)$');
final _int = RegExp(r'^[-+]?[0-9]+$');
final _float = RegExp(r'^[-+]?(\.[0-9]+|[0-9]+(\.[0-9]*)?)([eE][-+]?[0-9]+)?$');

/// Frontmatter fields read without package:yaml, for the shapes TickifyAI writes: `key: scalar`, `key:` (empty),
/// `key: []`, and a block list of scalars; comment and blank lines are allowed between keys. Returns null (so the
/// caller uses package:yaml) for anything else. Values are what package:yaml's core schema would give.
Map<String, Field>? fastFrontmatter(String yaml) {
  final lines = yaml.split('\n');
  final out = <String, Field>{};
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    if (l.trim().isEmpty || l.startsWith('#')) continue;
    final m = _key.firstMatch(l);
    if (m == null) return null;
    final key = m[1]!;
    if (out.containsKey(key)) return null;
    final rest = (m[2] ?? '').trim();
    if (rest.isEmpty) {
      final items = <Object?>[];
      var end = i;
      while (end + 1 < lines.length) {
        final next = lines[end + 1];
        final im = _item.firstMatch(next);
        if (im == null) {
          if (next.startsWith(' ') || next.startsWith('\t')) return null; // a map or something else nested
          break;
        }
        final v = _scalar(im[1]!.trim());
        if (v == _bail) return null;
        items.add(v);
        end++;
      }
      out[key] = Field(key, items.isEmpty ? null : items, i + 1, end + 1);
      i = end;
    } else if (rest == '[]') {
      out[key] = Field(key, <Object?>[], i + 1, i + 1);
    } else {
      final v = _scalar(rest);
      if (v == _bail) return null;
      out[key] = Field(key, v, i + 1, i + 1);
    }
  }
  return out;
}

const _bail = Object();

Object? _scalar(String s) {
  if (s.isEmpty) return null;
  final c = s[0];
  if (c == '"') {
    if (s.length < 2 || !s.endsWith('"')) return _bail;
    final inner = s.substring(1, s.length - 1);
    final b = StringBuffer();
    for (var k = 0; k < inner.length; k++) {
      final ch = inner[k];
      if (ch == '"') return _bail;
      if (ch != r'\') {
        b.write(ch);
        continue;
      }
      if (++k >= inner.length) return _bail;
      switch (inner[k]) {
        case '"' || r'\' || '/':
          b.write(inner[k]);
        case 'n':
          b.write('\n');
        case 't':
          b.write('\t');
        default:
          return _bail;
      }
    }
    return b.toString();
  }
  if (c == "'") {
    if (s.length < 2 || !s.endsWith("'")) return _bail;
    final inner = s.substring(1, s.length - 1);
    if (inner.replaceAll("''", '').contains("'")) return _bail;
    return inner.replaceAll("''", "'");
  }
  // Plain scalars: refuse anything with an indicator or a comment, which package:yaml reads differently.
  if ('[]{},#&*!|>%@`?:-'.contains(c) || s.contains(': ') || s.contains(' #') || s.endsWith(':') || s.contains('\t')) {
    if (!(c == '-' && _float.hasMatch(s))) return _bail;
  }
  switch (s) {
    case 'null' || 'Null' || 'NULL' || '~':
      return null;
    case 'true' || 'True' || 'TRUE':
      return true;
    case 'false' || 'False' || 'FALSE':
      return false;
  }
  if (_int.hasMatch(s)) return int.parse(s);
  if (_float.hasMatch(s)) return double.parse(s);
  if (s.startsWith('0x') || s.startsWith('0o') || s.startsWith('.')) return _bail;
  return s;
}

/// [body] split at `## ` headings outside fenced blocks: (the heading, or null for the text before the first; its
/// text).
List<(String?, String)> splitSections(String body) {
  final out = <(String?, String)>[];
  String? heading;
  var lines = <String>[];
  String? fence;
  for (final l in body.split('\n')) {
    final t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (l.startsWith('## ')) {
      out.add((heading, lines.join('\n')));
      heading = l.substring(3).trim();
      lines = [];
      continue;
    }
    lines.add(l);
  }
  out.add((heading, lines.join('\n')));
  return out;
}

/// A criteria section's [text] without its criteria (F-23), read exactly as [parseNote] reads them: top-level
/// `- [ ] ` lines outside fenced blocks, with the indented lines below them. Everything else stays.
String withoutCriteria(String text) {
  final lines = text.split('\n');
  final out = <String>[];
  String? fence;
  for (var i = 0; i < lines.length; i++) {
    final l = lines[i];
    final t = l.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
    } else if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
    } else if (_criterion.hasMatch(l)) {
      while (i + 1 < lines.length && lines[i + 1].startsWith(RegExp(r'\s')) && lines[i + 1].trim().isNotEmpty) {
        i++;
      }
      continue;
    }
    out.add(l);
  }
  return out.join('\n');
}

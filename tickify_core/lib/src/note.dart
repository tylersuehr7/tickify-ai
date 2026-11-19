import 'io.dart';
import 'problem.dart';

/// What a note is, from its location and `type:` (format/v2.md F-3).
enum NoteKind {
  /// The root `README.md` with `type: workspace` (F-1).
  workspaceReadme,

  /// `Pods/<ID>/README.md` with `type: pod` (F-5).
  podReadme,

  /// `Pods/<ID>/Projects/<P>/README.md` with `type: project` (F-32).
  projectReadme,

  /// A file in a pod's or a project's `Issues/` (F-10, F-11).
  issue,

  /// A file in a project's `Milestones/` (F-27).
  milestone,

  /// A file under `.templates/`: schema, not a note (F-7).
  template,

  /// Anything in a library (F-32).
  document,

  /// Markdown where the layout places none (F-3): not a document; inside `Pods/` it is a problem.
  other,
}

/// One frontmatter key: its value as plain Dart data and its 0-based line span in the file (both inclusive).
final class Field {
  /// Creates a field.
  const Field(this.key, this.value, this.startLine, this.endLine);

  /// The key.
  final String key;

  /// `String`, `int`, `double`, `bool`, `null`, `List<Object?>` or `Map<String, Object?>`.
  final Object? value;

  /// First line of the key.
  final int startLine;

  /// Last line of the value.
  final int endLine;
}

/// The header line under an issue's H1 (F-21), split into its parts. Raw text is kept; links are resolved later.
final class HeaderLine {
  /// Creates a header line.
  const HeaderLine(this.line, this.raw, {this.milestone, this.priority, this.parent, this.epic = false});

  /// 0-based line.
  final int line;

  /// The line as written.
  final String raw;

  /// The `**Milestone:**` part's value (a link), if present.
  final String? milestone;

  /// The `**Priority:**` part's name, if present.
  final String? priority;

  /// The `**Parent:**` part's value (a link), if present.
  final String? parent;

  /// Whether the line has the `**Epic**` part.
  final bool epic;
}

/// A `##` section (F-22). [name] is canonical (`Tickets` becomes `Issues`, F-36); [alias] is true when it was.
final class Section {
  /// Creates a section.
  const Section(this.name, this.line, {this.alias = false});

  /// Canonical name.
  final String name;

  /// 0-based line of the heading.
  final int line;

  /// Whether the heading used a read-only alias (F-36).
  final bool alias;
}

/// A criterion (F-23). [text] includes its indented continuation lines, joined with `\n`; [line] is the checkbox line
/// and [endLine] its last continuation line.
final class Criterion {
  /// Creates a criterion.
  const Criterion(this.checked, this.text, this.line, this.endLine, this.section);

  /// Whether it is checked (`[x]` or `[X]`).
  final bool checked;

  /// The text after the checkbox, with continuation lines.
  final String text;

  /// 0-based line of the checkbox.
  final int line;

  /// 0-based last line belonging to it.
  final int endLine;

  /// `Acceptance criteria` or `Exit criteria`.
  final String section;
}

/// A Log line (F-24). [author] is null for the pod lead.
final class LogEntry {
  /// Creates a Log entry.
  const LogEntry(this.date, this.author, this.session, this.text, this.line, {this.time});

  /// `HH:MM`, when the line has one (lines written before times were kept have only a date).
  final String? time;

  /// `YYYY-MM-DD`.
  final String date;

  /// `Human`, an agent's name, the word `agent`, or null (a person). Lines written before version 2 may name a
  /// member: a person too (`logAuthor` in rules.dart says which).
  final String? author;

  /// The session ID, if given.
  final String? session;

  /// The text after the colon.
  final String text;

  /// 0-based line.
  final int line;
}

/// A parsed note: everything a single file says on its own (TDP TD-3). Cross-file meaning comes later.
final class Note {
  /// Creates a note. Use `parseNote`.
  Note({
    required this.path,
    required this.text,
    required this.kind,
    required this.fields,
    required this.frontmatterEnd,
    required this.h1,
    required this.h1Line,
    required this.headerLine,
    required this.sections,
    required this.criteria,
    required this.log,
    required this.listLinks,
    required this.crlf,
    required this.finalNewline,
    required this.problems,
  });

  /// Workspace-relative path.
  final String path;

  /// The exact text read.
  final String text;

  /// `hashText(text)`, computed when first used (most loaded notes are never written).
  late final String hash = hashText(text);

  /// What the note is.
  final NoteKind kind;

  /// Frontmatter keys in file order.
  final Map<String, Field> fields;

  /// 0-based line of the closing `---`, or null without frontmatter.
  final int? frontmatterEnd;

  /// The H1 text (after `# `), if any.
  final String? h1;

  /// 0-based line of the H1.
  final int? h1Line;

  /// The header line, if the line after the H1 is one.
  final HeaderLine? headerLine;

  /// `##` sections in order.
  final List<Section> sections;

  /// Criteria in order.
  final List<Criterion> criteria;

  /// Log lines in order.
  final List<LogEntry> log;

  /// Wikilinks in the `## Issues` list (an epic's children, F-26), as written.
  final List<String> listLinks;

  /// Whether lines end with CRLF (F-36).
  final bool crlf;

  /// Whether the text ends with a line break (F-36).
  final bool finalNewline;

  /// Parse problems (syntax only; lint adds meaning).
  final List<Problem> problems;

  /// The note as JSON-safe data, for the app's cache (TDP TD-12). [Note.fromJson] restores it exactly.
  Map<String, Object?> toJson() => {
    'path': path,
    'text': text,
    'kind': kind.name,
    'fields': [
      for (final f in fields.values) [f.key, f.value, f.startLine, f.endLine],
    ],
    'fmEnd': frontmatterEnd,
    'h1': h1,
    'h1Line': h1Line,
    'header': headerLine == null
        ? null
        : [
            headerLine!.line,
            headerLine!.raw,
            headerLine!.milestone,
            headerLine!.priority,
            headerLine!.parent,
            headerLine!.epic,
          ],
    'sections': [
      for (final s in sections) [s.name, s.line, s.alias],
    ],
    'criteria': [
      for (final c in criteria) [c.checked, c.text, c.line, c.endLine, c.section],
    ],
    'log': [
      for (final l in log) [l.date, l.author, l.session, l.text, l.line, l.time],
    ],
    'listLinks': listLinks,
    'crlf': crlf,
    'finalNewline': finalNewline,
    'problems': [
      for (final p in problems) [p.code, p.message, p.line, p.severity.name],
    ],
  };

  /// Restores a note from [toJson].
  factory Note.fromJson(Map<String, Object?> j) {
    final path = j['path']! as String;
    final h = j['header'] as List?;
    return Note(
      path: path,
      text: j['text']! as String,
      kind: NoteKind.values.byName(j['kind']! as String),
      fields: {
        for (final f in (j['fields']! as List).cast<List<Object?>>())
          f[0]! as String: Field(f[0]! as String, f[1], f[2]! as int, f[3]! as int),
      },
      frontmatterEnd: j['fmEnd'] as int?,
      h1: j['h1'] as String?,
      h1Line: j['h1Line'] as int?,
      headerLine: h == null
          ? null
          : HeaderLine(
              h[0]! as int,
              h[1]! as String,
              milestone: h[2] as String?,
              priority: h[3] as String?,
              parent: h[4] as String?,
              epic: h[5]! as bool,
            ),
      sections: [
        for (final s in (j['sections']! as List).cast<List<Object?>>())
          Section(s[0]! as String, s[1]! as int, alias: s[2]! as bool),
      ],
      criteria: [
        for (final c in (j['criteria']! as List).cast<List<Object?>>())
          Criterion(c[0]! as bool, c[1]! as String, c[2]! as int, c[3]! as int, c[4]! as String),
      ],
      log: [
        for (final l in (j['log']! as List).cast<List<Object?>>())
          LogEntry(
            l[0]! as String,
            l[1] as String?,
            l[2] as String?,
            l[3]! as String,
            l[4]! as int,
            time: l.length > 5 ? l[5] as String? : null,
          ),
      ],
      listLinks: (j['listLinks']! as List).cast<String>(),
      crlf: j['crlf']! as bool,
      finalNewline: j['finalNewline']! as bool,
      problems: [
        for (final p in (j['problems']! as List).cast<List<Object?>>())
          Problem(
            p[0]! as String,
            p[1]! as String,
            path: path,
            line: p[2] as int?,
            severity: Severity.values.byName(p[3]! as String),
          ),
      ],
    );
  }

  /// A frontmatter value, or null.
  Object? operator [](String key) => fields[key]?.value;

  /// A text value: strings as-is, numbers as written, null when absent or empty.
  String? string(String key) {
    final v = this[key];
    if (v == null) return null;
    final s = v is String ? v : '$v';
    return s.isEmpty ? null : s;
  }

  /// A list value as strings; a missing or empty value is an empty list; a scalar is a one-item list.
  List<String> list(String key) {
    final v = this[key];
    if (v == null) return const [];
    if (v is List) return [for (final e in v) '$e'];
    final s = '$v';
    return s.isEmpty ? const [] : [s];
  }

  /// An integer value, or null.
  int? integer(String key) {
    final v = this[key];
    return v is int ? v : (v is String ? int.tryParse(v) : null);
  }
}

import 'note.dart';

final _link = RegExp(r'(!?)\[\[((?:[^\]\\]|\\.)+?)\]\]');
final _inlineCode = RegExp(r'`[^`\n]*`');
final _titleUnsafe = RegExp(r'[\\/:*?"<>|#^\[\]]');

/// A parsed wikilink (format/v2.md F-29).
final class WikiLink {
  /// Creates a link.
  const WikiLink(this.raw, this.target, {this.heading, this.block, this.alias, this.embed = false});

  /// Parses `[[target#heading|alias]]`, `[[target#^block]]` or `![[…]]`; `\|` (a pipe escaped in a table) counts as
  /// `|`. Returns null if [raw] isn't a wikilink.
  static WikiLink? parse(String raw) {
    final m = _link.matchAsPrefix(raw.trim());
    if (m == null || m.end != raw.trim().length) return null;
    var inner = m[2]!.replaceAll(r'\|', '|');
    String? alias;
    final bar = inner.indexOf('|');
    if (bar >= 0) {
      alias = inner.substring(bar + 1);
      inner = inner.substring(0, bar);
    }
    String? heading, block;
    final hash = inner.indexOf('#');
    if (hash >= 0) {
      final frag = inner.substring(hash + 1);
      inner = inner.substring(0, hash);
      if (frag.startsWith('^')) {
        block = frag.substring(1);
      } else {
        heading = frag;
      }
    }
    return WikiLink(raw.trim(), inner.trim(), heading: heading, block: block, alias: alias, embed: m[1] == '!');
  }

  /// The link as written.
  final String raw;

  /// The part before `#` and `|`; empty for a same-note link such as `[[#Heading]]`.
  final String target;

  /// The heading after `#`, if any.
  final String? heading;

  /// The block ID after `#^`, if any.
  final String? block;

  /// The display text after `|`, if any.
  final String? alias;

  /// Whether it is an embed (`![[…]]`).
  final bool embed;

  @override
  String toString() => raw;
}

/// Every wikilink in Markdown [text], skipping fenced code (F-25) and inline code (F-29).
List<WikiLink> linksIn(String text) => [for (final (_, l) in linksWithLines(text)) l];

/// Like [linksIn], with each link's 0-based line.
List<(int, WikiLink)> linksWithLines(String text) {
  final out = <(int, WikiLink)>[];
  String? fence;
  final lines = text.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final t = line.trimLeft();
    if (fence != null) {
      if (t.startsWith(fence)) fence = null;
      continue;
    }
    if (t.startsWith('```') || t.startsWith('~~~')) {
      fence = t.substring(0, 3);
      continue;
    }
    // Most lines have no link: skip the regexes for them (lint scans every line of every note).
    if (!line.contains('[[')) continue;
    final visible = line.contains('`') ? line.replaceAll(_inlineCode, '') : line;
    for (final m in _link.allMatches(visible)) {
      final l = WikiLink.parse(m[0]!);
      if (l != null) out.add((i, l));
    }
  }
  return out;
}

/// [text] with every link for which [rewrite] returns a new target rewritten in place: only the target part changes;
/// `#heading`, `#^block`, `|alias` (or `\|alias`) and the embed `!` are kept. Fenced and inline code are untouched.
String rewriteLinks(String text, String? Function(WikiLink link) rewrite) {
  final byLine = <int, List<WikiLink>>{};
  for (final (line, l) in linksWithLines(text)) {
    (byLine[line] ??= []).add(l);
  }
  if (byLine.isEmpty) return text;
  final lines = text.split('\n');
  byLine.forEach((i, links) {
    for (final l in links) {
      final target = rewrite(l);
      if (target == null) continue;
      final open = l.embed ? 3 : 2;
      final inner = l.raw.substring(open, l.raw.length - 2);
      final cut = inner.indexOf(RegExp(r'#|\\?\|'));
      final rest = cut < 0 ? '' : inner.substring(cut);
      lines[i] = lines[i].replaceAll(l.raw, '${l.embed ? '!' : ''}[[$target$rest]]');
    }
  });
  return lines.join('\n');
}

/// The title part of a filename (format/v2.md F-11): unsafe characters become `-`, whitespace runs collapse.
String sanitizeTitle(String title) => title.replaceAll(_titleUnsafe, '-').replaceAll(RegExp(r'\s+'), ' ').trim();

/// `[[<ID>]]`, the style for issues (F-31): never the title, so a retitled issue rewrites no link.
String issueLink(String id) => '[[$id]]';

/// `[[<path without .md>|<alias>]]`, the style for pod and project READMEs (F-31).
String pathLink(String path, String alias) =>
    '[[${path.endsWith('.md') ? path.substring(0, path.length - 3) : path}|$alias]]';

/// The outcome of resolving a link target (F-30).
sealed class Resolution {
  const Resolution();
}

/// Resolved to one file.
final class Resolved extends Resolution {
  /// Creates a resolution.
  const Resolved(this.path, {this.viaAlias = false, this.caseInsensitive = false});

  /// Workspace-relative path of the file.
  final String path;

  /// Whether it matched a note's `aliases` (step 3).
  final bool viaAlias;

  /// Whether it matched only case-insensitively (step 4; reported as a problem).
  final bool caseInsensitive;

  @override
  String toString() => 'Resolved($path${viaAlias ? ', alias' : ''}${caseInsensitive ? ', case-insensitive' : ''})';
}

/// More than one file matches; [candidates] lists them.
final class Ambiguous extends Resolution {
  /// Creates an ambiguous resolution.
  const Ambiguous(this.candidates);

  /// Every matching path, sorted.
  final List<String> candidates;

  @override
  String toString() => 'Ambiguous($candidates)';
}

/// Nothing matches.
final class Unresolved extends Resolution {
  /// The single unresolved value.
  const Unresolved();

  @override
  String toString() => 'Unresolved';
}

/// Resolves link targets the way Obsidian does (format/v2.md F-30, TDP TD-8).
final class LinkResolver {
  /// A resolver over every file [paths] (workspace-relative, with extensions) and each note's `aliases`.
  LinkResolver(Iterable<String> paths, [Map<String, List<String>> aliases = const {}]) {
    for (final path in paths) {
      final stem = path.endsWith('.md') ? path.substring(0, path.length - 3) : path;
      _exact[stem] = path;
      _exactLower.putIfAbsent(stem.toLowerCase(), () => []).add(path);
      _stems.add((stem, path));
      final name = stem.substring(stem.lastIndexOf('/') + 1);
      (_byName[name] ??= []).add(path);
      (_byNameLower[name.toLowerCase()] ??= []).add(path);
    }
    aliases.forEach((path, names) {
      for (final a in names) {
        _alias.putIfAbsent(a, () => []).add(path);
        _aliasLower.putIfAbsent(a.toLowerCase(), () => []).add(path);
      }
    });
  }

  /// A resolver over parsed [notes] (their `aliases` included) plus [otherPaths] (e.g. boards).
  factory LinkResolver.fromNotes(Iterable<Note> notes, [Iterable<String> otherPaths = const []]) => LinkResolver(
    [...notes.map((n) => n.path), ...otherPaths],
    {
      for (final n in notes)
        if (n.list('aliases').isNotEmpty) n.path: n.list('aliases'),
    },
  );

  final _exact = <String, String>{};
  final _exactLower = <String, List<String>>{};
  final _stems = <(String, String)>[];
  final _alias = <String, List<String>>{};
  final _aliasLower = <String, List<String>>{};
  final _byName = <String, List<String>>{};
  final _byNameLower = <String, List<String>>{};

  /// Resolves [target] (the part of a link before `#` and `|`; `.md` optional).
  Resolution resolve(String target) {
    final t = target.endsWith('.md') ? target.substring(0, target.length - 3) : target;
    if (t.isEmpty) return const Unresolved();
    // 1. exact path
    final exact = _exact[t];
    if (exact != null) return Resolved(exact);
    // 2. the only path ending with it
    final suffix = _suffixMatches(t, caseInsensitive: false);
    if (suffix.length == 1) return Resolved(suffix.single);
    // 3. the only note with that alias
    final alias = _alias[t] ?? const [];
    if (suffix.isEmpty && alias.length == 1) return Resolved(alias.single, viaAlias: true);
    if (suffix.length + alias.length > 1) return Ambiguous({...suffix, ...alias}.toList()..sort());
    // 4. the same, case-insensitively
    final lower = t.toLowerCase();
    final ci = {...?_exactLower[lower]};
    if (ci.length == 1) return Resolved(ci.single, caseInsensitive: true);
    final ciSuffix = ci.isEmpty ? _suffixMatches(t, caseInsensitive: true) : ci.toList();
    final ciAlias = _aliasLower[lower] ?? const [];
    final all = {...ciSuffix, ...ciAlias}.toList()..sort();
    if (all.length == 1) return Resolved(all.single, viaAlias: ciSuffix.isEmpty, caseInsensitive: true);
    if (all.length > 1) return Ambiguous(all);
    // 5.
    return const Unresolved();
  }

  List<String> _suffixMatches(String t, {required bool caseInsensitive}) {
    // A bare name is a lookup; only partial paths (with `/`) scan.
    if (!t.contains('/')) {
      return List.of((caseInsensitive ? _byNameLower[t.toLowerCase()] : _byName[t]) ?? const <String>[]);
    }
    final needle = caseInsensitive ? t.toLowerCase() : t;
    return [
      for (final (stem, path) in _stems)
        if ((caseInsensitive ? stem.toLowerCase() : stem) case final s when s == needle || s.endsWith('/$needle')) path,
    ];
  }
}

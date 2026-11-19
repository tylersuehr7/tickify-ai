/// What the `[[` menu offers: issues, documents, projects and milestones whose names match what is typed, each with
/// the link to insert (in the style format/v1.md F-31 uses for it).
library;

import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/fuzzy.dart';

/// One suggestion: [label] and [detail] for the menu, [link] the `[[…]]` to insert.
class LinkSuggestion {
  /// Creates a suggestion.
  const LinkSuggestion(this.kind, this.label, this.detail, this.link);

  /// Issue, Document, Project, Milestone, or New for a document that does not exist yet.
  final String kind;

  /// The name.
  final String label;

  /// Where it is.
  final String detail;

  /// The wikilink.
  final String link;
}

/// The note link for [path]: just its name when that finds it, else its path with the name as alias.
String documentLink(Workspace ws, String path) {
  final name = p.basenameWithoutExtension(path);
  final r = ws.resolver.resolve(name);
  return r is Resolved && r.path == path ? '[[$name]]' : pathLink(path, name);
}

/// Suggestions for [query] in [ws], best first, at most [limit]; never the note at [fromPath] itself. With a query
/// that names nothing exactly, the last suggestion links to a new document of that name.
List<LinkSuggestion> linkSuggestions(Workspace ws, String query, {String? fromPath, int limit = 8}) {
  final all = <LinkSuggestion>[
    for (final i in ws.issues.values) LinkSuggestion('Issue', '${i.id} ${i.title}', i.status, issueLink(i.id, i.title)),
    for (final n in ws.notes.values)
      if (n.kind == NoteKind.document && n.path != fromPath)
        LinkSuggestion(
          'Document',
          n.h1 ?? p.basenameWithoutExtension(n.path),
          p.dirname(n.path),
          documentLink(ws, n.path),
        ),
    for (final pr in ws.projects.values) ...[
      LinkSuggestion('Project', '${pr.id} ${pr.title}', pr.teamKey, pathLink(pr.readme.path, '${pr.id} ${pr.title}')),
      for (final m in pr.milestones.values)
        LinkSuggestion('Milestone', m.title, '${pr.id} ${pr.title}', pathLink(m.note.path, m.title)),
    ],
  ];
  final q = query.trim();
  final List<LinkSuggestion> found;
  if (q.isEmpty) {
    // Nothing typed yet: documents first (what a document most often links to), then projects.
    found = [...all.where((s) => s.kind == 'Document'), ...all.where((s) => s.kind == 'Project')].take(limit).toList();
  } else {
    final scored = [
      for (final (k, s) in all.indexed)
        if (fuzzyScore(q, s.label) case final score?) (score, k, s),
    ]..sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
    found = [for (final (_, _, s) in scored.take(limit)) s];
  }
  final named = all.any((s) => s.label.toLowerCase() == q.toLowerCase());
  if (q.isNotEmpty && !named) {
    final title = sanitizeTitle(q);
    if (title.isNotEmpty) {
      found.add(LinkSuggestion('New', 'New document “$title”', 'Created when you open the link', '[[$title]]'));
    }
  }
  return found;
}

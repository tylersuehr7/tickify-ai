import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:flutter/services.dart';
import 'package:markdown/markdown.dart' as md;
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/markdown/markdown_view.dart';
import '../common/theme.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../mermaid_viewer/mermaid_style.dart';
import 'embeds.dart';
import 'link_preview.dart';

/// How a note is shared.
enum ExportFormat {
  /// One self-contained `.html` file.
  html('html', 'HTML'),

  /// A paginated `.pdf`, printed from the same HTML.
  pdf('pdf', 'PDF');

  const ExportFormat(this.extension, this.label);

  /// The file extension.
  final String extension;

  /// What menus call it.
  final String label;
}

const _mime = {
  '.png': 'image/png',
  '.jpg': 'image/jpeg',
  '.jpeg': 'image/jpeg',
  '.gif': 'image/gif',
  '.webp': 'image/webp',
};

/// The ```mermaid sources in [body], in order.
List<String> mermaidSources(String body) => [
  for (final m in RegExp(
    r'^ {0,3}(`{3,}|~{3,})\s*mermaid\s*\n([\s\S]*?)\n {0,3}\1\s*$',
    multiLine: true,
  ).allMatches(body))
    m[2]!,
];

/// The note at [path] as one HTML page to share, readable on its own: its title, then its body. Images in the
/// workspace and the drawn [diagrams] (PNG by Mermaid source) are inside it; wikilinks read as the names they show,
/// since the notes they lead to are not part of it; a board embed is a list of its issues; task boxes are drawn. HTML
/// typed into the note is shown as text: nothing in a shared page runs.
String noteHtml(
  Workspace ws,
  String root,
  String path, {
  Map<String, MermaidImage> diagrams = const {},
  required DateTime at,
}) {
  final note = ws.notes[path]!;
  final title = describeNote(ws, path).title;
  final nodes = parseMarkdownFresh(noteBodyText(note), encodeHtml: true);
  _rewrite(nodes, ws, root, path, diagrams);
  final body = md.HtmlRenderer().render(nodes);
  final day = at.toIso8601String().substring(0, 10);
  return '''<!doctype html>
<html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>${const HtmlEscape().convert(title)}</title>
<style>$_css</style></head>
<body><main>
$body
</main>
<footer>Shared from TickifyAI · $day</footer>
</body></html>
''';
}

/// Rewrites [nodes] in place for a page that stands alone (see [noteHtml]).
void _rewrite(List<md.Node> nodes, Workspace ws, String root, String fromPath, Map<String, MermaidImage> diagrams) {
  for (var k = 0; k < nodes.length; k++) {
    final n = nodes[k];
    // Text is HTML-escaped by now; a literal `<` means HTML typed into the note. It is shown as text, never run.
    if (n is md.Text && n.text.contains('<')) {
      nodes[k] = md.Text(const HtmlEscape(HtmlEscapeMode.element).convert(n.text));
    }
    if (n is! md.Element) continue;
    final replaced = switch (n.tag) {
      'wikilink' => _wikilink(n, ws, root, fromPath),
      'img' => _image(n, ws, root, fromPath),
      'pre' => _diagram(n, diagrams),
      _ => null,
    };
    if (replaced != null) {
      nodes[k] = replaced;
    } else if (n.children != null) {
      _rewrite(n.children!, ws, root, fromPath, diagrams);
    }
  }
}

md.Element? _wikilink(md.Element e, Workspace ws, String root, String fromPath) {
  final target = e.attributes['target']!;
  if (e.attributes['embed'] != null) {
    final image = _dataUri(ws, root, fromPath, target);
    if (image != null) return md.Element.withTag('img')..attributes.addAll({'src': image, 'alt': target});
    final board = boardEmbedTarget(ws, target, fromPath: fromPath);
    if (board != null) {
      final issues = ws.index.workOrder(board.project, milestone: board.milestone);
      final name = board.milestone == null ? board.project.title : board.project.milestones[board.milestone]!.title;
      return md.Element('div', [
        md.Element.text('p', '$name · ${issues.length} issues'),
        md.Element('ul', [for (final i in issues) md.Element.text('li', '${i.id} ${i.title} (${i.status})')]),
      ])..attributes['class'] = 'embed';
    }
  }
  return md.Element.text('span', e.textContent)..attributes['class'] = 'link';
}

md.Element? _image(md.Element e, Workspace ws, String root, String fromPath) {
  final src = Uri.decodeFull(e.attributes['src'] ?? '');
  if (src.startsWith('http:') || src.startsWith('https:') || src.startsWith('data:')) return null;
  final data = _dataUri(ws, root, fromPath, src);
  if (data == null) return null;
  return md.Element.withTag('img')..attributes.addAll({...e.attributes, 'src': data});
}

md.Element? _diagram(md.Element e, Map<String, MermaidImage> diagrams) {
  final code = e.children?.whereType<md.Element>().firstOrNull;
  if (code?.attributes['class'] != 'language-mermaid') return null;
  // The page's text is HTML-escaped by now; the diagrams are keyed by their source as typed.
  final source = e.textContent
      .replaceFirst(RegExp(r'\n$'), '')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&amp;', '&');
  final drawn = diagrams[source];
  final png = drawn?.png;
  if (drawn == null || png == null) return null;
  return md.Element.withTag('img')
    ..attributes.addAll({
      'src': 'data:image/png;base64,${base64Encode(png)}',
      'alt': 'Diagram',
      'class': 'diagram',
      // Its size in points: the picture has more pixels than that, for print.
      if (drawn.width > 0) 'width': drawn.width.round().toString(),
    });
}

/// An image in the workspace (beside [fromPath], or one a link resolves to) as a data URI, or null.
String? _dataUri(Workspace ws, String root, String fromPath, String target) {
  final name = target.split('|').first.split('#').first.trim();
  final mime = _mime[p.extension(name).toLowerCase()];
  if (mime == null) return null;
  final beside = p.posix.normalize(p.posix.join(p.posix.dirname(fromPath), name));
  var rel = ws.otherPaths.contains(beside) ? beside : null;
  if (rel == null) {
    final r = ws.resolver.resolve(name);
    if (r is Resolved) rel = r.path;
  }
  final file = rel == null ? null : File(p.join(root, rel));
  if (file == null || !file.existsSync()) return null;
  return 'data:$mime;base64,${base64Encode(file.readAsBytesSync())}';
}

/// Shares the note at [path] as [format]: draws its diagrams, builds the page, asks where it goes and writes it there
/// (a PDF is printed from the page by macOS). Returns where it went; null when cancelled.
Future<String?> exportNote(WorkspaceRepository repository, String path, ExportFormat format) async {
  final ws = repository.workspace, root = repository.root;
  final note = ws?.notes[path];
  if (ws == null || root == null || note == null) return null;
  final diagrams = <String, MermaidImage>{};
  // A shared page is light, on white, and printed: the app's light diagram style, twice as sharp.
  final theme = mermaidTheme(ThemeTokens.light, canvas: const Color(0xFFFFFFFF));
  for (final code in mermaidSources(noteBodyText(note))) {
    final drawn = await renderMermaid(code, theme: theme, scale: 2);
    if (drawn.png != null) diagrams[code] = drawn;
  }
  final html = noteHtml(ws, root, path, diagrams: diagrams, at: repository.clock.now());
  final name = '${sanitizeTitle(describeNote(ws, path).title)}.${format.extension}';
  final target = await pickSaveFile(name, format.extension);
  if (target == null) return null;
  try {
    switch (format) {
      case ExportFormat.html:
        await File(target).writeAsString(html);
      case ExportFormat.pdf:
        await printPdf(html, target);
    }
  } on Object catch (e) {
    repository.notice.value = Notice('Could not export: $e', error: true);
    return null;
  }
  repository.notice.value = Notice('Exported ${p.basename(target)}');
  return target;
}

const _css = '''
:root { color-scheme: light; }
body { margin: 0; background: #fff; color: #1f2328; font: 15px/1.6 -apple-system, BlinkMacSystemFont, "Inter",
  "Segoe UI", sans-serif; -webkit-font-smoothing: antialiased; }
main { max-width: 760px; margin: 0 auto; padding: 48px 32px 24px; }
h1, h2, h3, h4 { line-height: 1.25; margin: 1.6em 0 .5em; font-weight: 650; }
h1 { font-size: 30px; margin-top: 0; } h2 { font-size: 22px; } h3 { font-size: 18px; } h4 { font-size: 15px; }
p, ul, ol, table, pre, blockquote { margin: 0 0 1em; }
ul, ol { padding-left: 1.5em; } li { margin: .2em 0; }
li:has(> input[type=checkbox]) { list-style: none; margin-left: -1.4em; }
input[type=checkbox] { margin: 0 .5em 0 0; vertical-align: -1px; }
a, .link { color: #5b5bd6; text-decoration: none; }
code { font: 13px/1.5 ui-monospace, "SF Mono", Menlo, monospace; background: #f3f4f6; padding: .1em .35em;
  border-radius: 4px; }
pre { background: #f6f8fa; padding: 14px 16px; border-radius: 8px; overflow-x: auto; }
pre code { background: none; padding: 0; }
blockquote { border-left: 3px solid #d0d7de; padding: 0 1em; color: #57606a; }
table { border-collapse: collapse; width: 100%; } th, td { border: 1px solid #d0d7de; padding: 6px 10px;
  text-align: left; } th { background: #f6f8fa; }
img { max-width: 100%; border-radius: 6px; } img.diagram { display: block; height: auto; margin: 0 auto 1em; border-radius: 0; }
hr { border: 0; border-top: 1px solid #d8dee4; margin: 2em 0; }
.embed { border: 1px solid #d0d7de; border-radius: 8px; padding: 10px 16px 2px; margin: 0 0 1em; }
.embed p { font-weight: 600; margin-bottom: .4em; }
footer { max-width: 760px; margin: 0 auto; padding: 16px 32px 48px; color: #8c959f; font-size: 12px; }

@media print { main { padding: 0; } footer { padding: 16px 0 0; } h1, h2, h3 { break-after: avoid; }
  pre, table, img, .embed { break-inside: avoid; } }
''';

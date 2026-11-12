import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/markdown/note_body.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../projects/status_glyphs.dart';

/// The first few lines of [body]'s prose, Markdown marks dropped: what a preview shows.
String previewExcerpt(String body, {int maxChars = 220}) {
  final prose = [
    for (final line in body.split('\n'))
      if (line.trim().isNotEmpty && !line.startsWith('#') && !line.startsWith('|') && !line.startsWith('```'))
        line
            .replaceAllMapped(RegExp(r'!?\[\[(?:[^\]|]*\|)?([^\]]*)\]\]'), (m) => m[1]!)
            .replaceAllMapped(RegExp(r'\[([^\]]*)\]\([^)]*\)'), (m) => m[1]!)
            .replaceAll(RegExp(r'[*_`~]'), '')
            .replaceFirst(RegExp(r'^\s*([-+>]|\d+[.)])\s+(\[[ xX]\]\s)?'), '')
            .trim(),
  ].join(' ');
  return prose.length <= maxChars ? prose : '${prose.substring(0, maxChars).trimRight()}…';
}

/// The card shown while a link to [path] is hovered: an issue's status, ID and title, a project's or milestone's
/// status, a document's title; then the first lines of what it says. Null for what has no note (a board, a file).
Widget? linkPreview(Workspace ws, String path) {
  final note = ws.notes[path];
  if (note == null) return null;
  final issue = ws.issues.values.where((i) => i.path == path).firstOrNull;
  final project = ws.projects.values.where((pr) => pr.readme.path == path).firstOrNull;
  final milestone = [for (final pr in ws.projects.values) ...pr.milestones.values.where((m) => m.note.path == path)]
      .firstOrNull;
  final (String? glyph, String? kicker, String title) = switch ((issue, project, milestone)) {
    (final i?, _, _) => (i.status, i.id, i.title),
    (_, final pr?, _) => (statusGlyphFor(projectStatus(pr)), pr.id, pr.title),
    (_, _, final m?) => (milestoneGlyphFor(m.status), m.id, m.title),
    _ => (null, null, note.h1 ?? p.basenameWithoutExtension(path)),
  };
  return _PreviewCard(
    key: ValueKey('preview-$path'),
    glyph: glyph,
    kicker: kicker,
    title: title,
    excerpt: previewExcerpt(noteBody(note)),
  );
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    super.key,
    required this.glyph,
    required this.kicker,
    required this.title,
    required this.excerpt,
  });
  final String? glyph, kicker;
  final String title, excerpt;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      width: 340,
      padding: const EdgeInsets.all(ThemeTokens.s4),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
        boxShadow: ThemeTokens.popoverShadow,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (glyph != null) ...[StatusIcon(glyph!), const SizedBox(width: ThemeTokens.s2)],
              if (kicker != null) ...[
                Text(kicker!, style: t.mono.copyWith(color: t.textDim)),
                const SizedBox(width: ThemeTokens.s2),
              ],
              Expanded(
                child: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis, style: t.heading),
              ),
            ],
          ),
          if (excerpt.isNotEmpty) ...[
            const SizedBox(height: ThemeTokens.s2),
            Text(
              excerpt,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: t.small.copyWith(color: t.textDim, height: 1.45),
            ),
          ],
        ],
      ),
    );
  }
}

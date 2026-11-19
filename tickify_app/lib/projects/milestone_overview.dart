// The milestone page's Overview tab: its Description and Additional notes, each edited in place.
part of 'milestone_page.dart';

/// A milestone's two sections (format/v2.md F-27) in the column a document is read in: each is its Markdown,
/// rendered, and on click an editor. Saving one writes that section of the note and nothing else.
class _Overview extends StatelessWidget {
  const _Overview({required this.repository, required this.nav, required this.milestone});
  final WorkspaceRepository repository;
  final Nav nav;
  final Milestone milestone;

  static const _placeholders = {
    'Description': 'Describe what this milestone delivers…',
    'Additional notes': 'Add notes: decisions, constraints, what it leaves out…',
  };

  String? _resolve(String target) {
    final r = repository.workspace?.resolver.resolve(target.split('#').first.split('|').first);
    return r is Resolved ? r.path : null;
  }

  void _follow(String target) {
    final ws = repository.workspace, to = _resolve(target);
    if (ws != null && to != null) nav.go(targetForPath(ws, to));
  }

  /// Writes [text] as section [heading] of the note as it is now on disk (not as it was when the page was drawn).
  void _save(String heading, String text) {
    final problem = sectionTextProblem(text);
    if (problem != null) {
      repository.notice.value = Notice(problem, error: true);
      return;
    }
    final note = repository.workspace?.notes[milestone.note.path];
    if (note == null) return;
    repository.apply(
      WriteBody(note.path, withMilestoneSection(noteBodyText(note), heading, text), baseHash: note.hash),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ws = repository.workspace!;
    final note = milestone.note;
    final body = noteBodyText(note);
    Widget render(String markdown) => MarkdownView(
      markdown,
      onLink: _follow,
      linkable: (t) => _resolve(t) != null,
      preview: (t) {
        final to = _resolve(t);
        return to == null ? null : linkPreview(ws, to);
      },
      embed: noteEmbeds(repository, nav, fromPath: note.path),
      codeBlock: diagramBlocks,
    );
    return SingleChildScrollView(
      key: const ValueKey('milestone-overview'),
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s4, ThemeTokens.s6, ThemeTokens.s6),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: documentWidth),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final heading in milestoneSectionNames)
                ProseSection(
                  key: ValueKey('milestone-section-${note.path}-$heading'),
                  heading: heading,
                  text: milestoneSection(body, heading),
                  writable: ws.info.writable,
                  placeholder: _placeholders[heading],
                  render: render,
                  onSave: (text) => _save(heading, text),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

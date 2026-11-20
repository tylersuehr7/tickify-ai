import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../ai/prompt_dialog.dart';
import '../ai/prompts.dart';
import '../common/dates.dart';
import '../common/markdown/markdown_view.dart';
import '../common/markdown/prose_section.dart';
import '../common/markdown/prose_style.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../document_editor/backlinks.dart';
import '../document_editor/embeds.dart';
import '../mermaid_viewer/mermaid_diagram.dart';
import '../shell/nav.dart';
import '../shell/navigation_rules.dart';
import '../shell/shell_scope.dart';
import 'issue_rules.dart';

part 'issue_body.dart';
part 'issue_properties.dart';

const _priorityNames = ['No priority', 'Urgent', 'High', 'Medium', 'Low'];

/// Keys shown in the property sidebar's fixed rows or elsewhere on the page; the rest are listed generically.
const _shownKeys = {
  'id', 'title', 'type', 'status', 'priority', 'milestone', 'labels', 'parent', 'waiting_on', 'blocked_by', //
  'claimed_by', 'claimed_at', 'created', 'updated',
};

/// The issue page (PRD UX-5): body on the left, properties on the right, relations and Activity below the body.
/// With [peek] it is one narrow column for the side panel beside a list (UX-6).
class IssuePage extends StatelessWidget {
  /// Creates the page for [id].
  const IssuePage({
    super.key,
    required this.repository,
    required this.nav,
    required this.id,
    this.peek = false,
    this.onClose,
  });

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (links and relations open issues).
  final Nav nav;

  /// The issue.
  final String id;

  /// The side-panel layout.
  final bool peek;

  /// Closes the peek panel.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([repository, nav.selection.addingSection]),
    builder: (context, _) {
      final ws = repository.workspace;
      final i = ws?.issue(id);
      if (ws == null || i == null) return Center(child: TText('$id is not in the workspace', kind: TextKind.dim));
      return peek ? _peek(context, ws, i) : _page(context, ws, i);
    },
  );

  void _open(String id) => nav.go(IssueTarget(id));

  Widget _header(Workspace ws, Issue i) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          TText(i.id, kind: TextKind.mono),
          if (i.type == IssueType.epic) ...[const SizedBox(width: ThemeTokens.s3), const TChip('epic')],
          const Spacer(),
          if (!peek) ...[
            AiPromptButton(
              title: '${i.id} ${i.title}',
              kind: PromptKind.draft,
              build: () => issueDraftPrompt(
                repository.workspace ?? ws,
                repository.workspace?.issue(i.id) ?? i,
                root: repository.root,
              ),
            ),
            const SizedBox(width: ThemeTokens.s2),
          ],
          if (!peek)
            AiPromptButton(
              title: '${i.id} ${i.title}',
              build: () => issuePrompt(
                repository.workspace ?? ws,
                repository.workspace?.issue(i.id) ?? i,
                root: repository.root,
              ),
            ),
          if (peek) ...[
            TButton('Open', kind: ButtonKind.ghost, shortcut: '↵', onPressed: () => _open(i.id)),
            TButton('Close', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: onClose),
          ],
        ],
      ),
      const SizedBox(height: ThemeTokens.s3),
      ValueListenableBuilder(
        valueListenable: nav.selection.editingTitle,
        builder: (context, editing, _) => editing == i.id && !peek
            ? _TitleEditor(
                key: ValueKey('title-editor-${i.id}'),
                title: i.title,
                onDone: (title) {
                  nav.selection.editingTitle.value = null;
                  if (title != null && title.trim().isNotEmpty && title.trim() != i.title) {
                    repository.apply(SetTitle(i.id, title.trim()));
                  }
                },
              )
            : GestureDetector(
                key: const ValueKey('title'),
                onTap: peek ? null : () => nav.selection.editingTitle.value = i.id,
                child: NoteTitle(i.title, maxLines: null),
              ),
      ),
    ],
  );

  Widget _main(BuildContext context, Workspace ws, Issue i) {
    final writable = ws.info.writable && !peek;
    final adding = nav.selection.addingSection;
    final pending = writable && adding.value?.issue == i.id ? adding.value!.section : null;
    final blocks = issueBlocks(i, adding: pending);
    // The add field goes under the first section new criteria go to (a note may repeat the heading).
    final addAt = blocks.indexWhere((b) => b.heading == _addSection(i));
    // The section being added is in the file, or was left empty: it is no longer "being added".
    void settled(String section) {
      if (adding.value == (issue: i.id, section: section)) adding.value = null;
    }

    Widget render(String markdown) => MarkdownView(
      markdown,
      onLink: (t) => _followLink(ws, i, t),
      linkable: (t) => _linkTarget(ws, i, t) != null,
      embed: noteEmbeds(repository, nav, fromPath: i.path),
      codeBlock: diagramBlocks,
    );
    final missing = writable ? addableSections(i) : const <String>[];
    final addSection = _AddSection(
      sections: missing,
      onAdd: (section) => adding.value = (issue: i.id, section: section),
    );
    final addSectionAfter = blocks.indexWhere((b) => b.heading == 'Description' || b.heading == 'Why');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // A section that comes or goes moves what is below it, instead of jumping.
        AnimatedSize(
          key: ValueKey('sections-${i.id}'),
          duration: ThemeTokens.quick,
          curve: Curves.easeOut,
          alignment: Alignment.topCenter,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (k, (:heading, :text, :inFile)) in blocks.indexed) ...[
                if (heading != null && _criteriaSections(i).contains(heading)) ...[
                  MarkdownView('## $heading'),
                  _Criteria(
                    repository: repository,
                    issue: i,
                    section: heading,
                    addField: k == addAt && writable,
                    adding: !inFile,
                    onSettled: () => settled(heading),
                  ),
                  if (withoutCriteria(text).trim().isNotEmpty) render(withoutCriteria(text)),
                ] else if (heading != null && !_fixedSections.contains(heading)) ...[
                  // Description, Scope, Findings, Notes…: click to edit in place (just that section is written).
                  if (inFile || writable)
                    ProseSection(
                      key: ValueKey('section-${i.id}-$heading'),
                      heading: heading,
                      text: text,
                      writable: writable,
                      placeholder: sectionPlaceholders[heading],
                      startEditing: !inFile && heading == pending,
                      // An optional section with no text goes, heading and all.
                      removeWhenEmpty: optionalIssueSections.contains(heading),
                      onCancel: () => settled(heading),
                      onSave: (text) async {
                        if (inFile || text.isNotEmpty) await repository.apply(SetSection(i.id, heading, text));
                        settled(heading);
                      },
                      render: render,
                    ),
                ] else if ('${heading ?? ''}$text'.trim().isNotEmpty)
                  render(heading == null ? text : '## $heading\n$text'),
                // Add section sits right under the Description, above whatever sections the issue has.
                if (k == addSectionAfter && missing.isNotEmpty) addSection,
              ],
              if (addSectionAfter < 0 && missing.isNotEmpty) addSection,
            ],
          ),
        ),
        _Relations(ws: ws, issue: i, onOpen: _open),
        Backlinks(repository: repository, nav: nav, path: i.path),
        const SizedBox(height: ThemeTokens.s5),
        _Activity(
          ws: ws,
          issue: i,
          onLog: (text) => repository.apply(AppendLog(i.id, text)),
          onLink: (t) => _followLink(ws, i, t),
          linkable: (t) => _linkTarget(ws, i, t) != null,
        ),
      ],
    );
  }

  /// Sections that are not prose to edit: an epic's issue list (an embed).
  static const _fixedSections = {'Issues'};

  /// Sections drawn as criteria (clickable boxes, an add field): those holding criteria, plus the one new criteria go to.
  static Set<String> _criteriaSections(Issue i) => {for (final c in i.note.criteria) c.section, _addSection(i)};

  static String _addSection(Issue i) => i.type == IssueType.epic ? 'Exit criteria' : 'Acceptance criteria';

  Issue? _linkTarget(Workspace ws, Issue from, String target) =>
      ws.index.resolveIssue(target, from.podKey, fromPath: from.path);

  void _followLink(Workspace ws, Issue from, String target) {
    final to = _linkTarget(ws, from, target);
    if (to != null) _open(to.id);
  }

  Widget _page(BuildContext context, Workspace ws, Issue i) {
    final t = TickifyTheme.of(context);
    // The issue, then where its file is at the bottom (its edits are written at once: no save state).
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _columns(context, t, ws, i)),
        PathBar(path: i.path, crumbs: _crumbs(ws, i), onCopyPath: () => repository.copyPath(i.path)),
      ],
    );
  }

  /// Where the issue is in the app (not its file's folders: a Triage-folder issue moved to Backlog is in Issues).
  List<Crumb> _crumbs(Workspace ws, Issue i) {
    final pod = ws.pod(i.podKey);
    final project = i.projectId == null ? null : ws.project(i.projectId!);
    final section = issueSection(ws, i);
    return [
      (label: pod?.name ?? i.podKey, onTap: null),
      switch (section) {
        TriageTarget() => (label: 'Triage', onTap: () => nav.go(section)),
        PodIssuesTarget() => (label: 'Issues', onTap: () => nav.go(section)),
        _ => (label: 'Projects', onTap: () => nav.go(section)),
      },
      if (project != null) (label: '${project.id} ${project.title}', onTap: () => nav.go(ProjectTarget(project.id))),
      (label: '${i.id} ${i.title}', onTap: null),
    ];
  }

  Widget _columns(BuildContext context, ThemeTokens t, Workspace ws, Issue i) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('issue-main'),
            padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s5, ThemeTokens.s6, ThemeTokens.s6),
            children: [
              _header(ws, i),
              const SizedBox(height: ThemeTokens.s5),
              _main(context, ws, i),
            ],
          ),
        ),
        Container(
          width: 280,
          decoration: BoxDecoration(
            color: t.surface,
            border: Border(left: BorderSide(color: t.border)),
          ),
          child: ListView(
            key: const ValueKey('issue-properties'),
            padding: const EdgeInsets.all(ThemeTokens.s5),
            children: [_Properties(ws: ws, issue: i, onOpen: _open)],
          ),
        ),
      ],
    );
  }

  Widget _peek(BuildContext context, Workspace ws, Issue i) => ListView(
    key: const ValueKey('issue-peek'),
    padding: const EdgeInsets.all(ThemeTokens.s5),
    children: [
      _header(ws, i),
      const SizedBox(height: ThemeTokens.s4),
      _Properties(ws: ws, issue: i, onOpen: _open, compact: true),
      const SizedBox(height: ThemeTokens.s4),
      const TDivider(),
      const SizedBox(height: ThemeTokens.s4),
      _main(context, ws, i),
    ],
  );
}

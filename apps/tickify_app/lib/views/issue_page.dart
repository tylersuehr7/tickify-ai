import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import '../state/prompts.dart';
import 'embeds.dart';
import 'markdown_view.dart';
import 'path_bar.dart';
import 'pickers.dart';
import 'prompt_dialog.dart';
import 'sidebar.dart' show issueSection;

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
    required this.controller,
    required this.nav,
    required this.id,
    this.peek = false,
    this.onClose,
  });

  /// App state.
  final WorkspaceController controller;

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
    listenable: controller,
    builder: (context, _) {
      final ws = controller.workspace;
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
          if (i.type == IssueType.epic) ...[const SizedBox(width: TickityThemeTokens.s3), const TChip('epic')],
          const Spacer(),
          if (!peek) ...[
            AiPromptButton(
              title: '${i.id} ${i.title}',
              kind: PromptKind.draft,
              build: () => issueDraftPrompt(
                controller.workspace ?? ws,
                controller.workspace?.issue(i.id) ?? i,
                root: controller.root,
              ),
            ),
            const SizedBox(width: TickityThemeTokens.s2),
          ],
          if (!peek)
            AiPromptButton(
              title: '${i.id} ${i.title}',
              build: () => issuePrompt(
                controller.workspace ?? ws,
                controller.workspace?.issue(i.id) ?? i,
                root: controller.root,
              ),
            ),
          if (peek) ...[
            TButton('Open', kind: ButtonKind.ghost, shortcut: '↵', onPressed: () => _open(i.id)),
            TButton('Close', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: onClose),
          ],
        ],
      ),
      const SizedBox(height: TickityThemeTokens.s3),
      ValueListenableBuilder(
        valueListenable: controller.editingTitle,
        builder: (context, editing, _) => editing == i.id && !peek
            ? _TitleEditor(
                key: ValueKey('title-editor-${i.id}'),
                title: i.title,
                onDone: (title) {
                  controller.editingTitle.value = null;
                  if (title != null && title.trim().isNotEmpty && title.trim() != i.title) {
                    controller.apply(SetTitle(i.id, title.trim()));
                  }
                },
              )
            : GestureDetector(
                key: const ValueKey('title'),
                onTap: peek ? null : () => controller.editingTitle.value = i.id,
                child: TText(i.title, kind: TextKind.title, maxLines: null),
              ),
      ),
    ],
  );

  Widget _main(BuildContext context, Workspace ws, Issue i) {
    final body = noteBody(i.note);
    final sections = splitSections(body);
    // The add field goes under the first section new criteria go to (a note may repeat the heading).
    final addAt = sections.indexWhere((s) => s.$1 == _addSection(i));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, (heading, text)) in sections.indexed)
          if (heading != null && _criteriaSections(i).contains(heading)) ...[
            MarkdownView('## $heading'),
            _Criteria(controller: controller, issue: i, section: heading, addField: k == addAt),
            if (withoutCriteria(text).trim().isNotEmpty)
              MarkdownView(
                withoutCriteria(text),
                onLink: (t) => _followLink(ws, i, t),
                linkable: (t) => _linkTarget(ws, i, t) != null,
                embed: boardEmbeds(controller, nav, fromPath: i.path),
              ),
          ] else if (heading != null && !_fixedSections.contains(heading))
            // Why, Scope, Out of scope, Notes…: click to edit in place (just that section is written).
            _ProseSection(
              key: ValueKey('section-${i.id}-$heading'),
              controller: controller,
              issue: i.id,
              heading: heading,
              text: text,
              writable: ws.info.writable && !peek,
              render: (md) => MarkdownView(
                md,
                onLink: (t) => _followLink(ws, i, t),
                linkable: (t) => _linkTarget(ws, i, t) != null,
                embed: boardEmbeds(controller, nav, fromPath: i.path),
              ),
            )
          else if ('${heading ?? ''}$text'.trim().isNotEmpty)
            MarkdownView(
              heading == null ? text : '## $heading\n$text',
              onLink: (t) => _followLink(ws, i, t),
              linkable: (t) => _linkTarget(ws, i, t) != null,
              embed: boardEmbeds(controller, nav, fromPath: i.path),
            ),
        _Relations(ws: ws, issue: i, onOpen: _open),
        const SizedBox(height: TickityThemeTokens.s5),
        _Activity(
          ws: ws,
          issue: i,
          onLog: (text) => controller.apply(AppendLog(i.id, text)),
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
      ws.index.resolveIssue(target, from.teamKey, fromPath: from.path);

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
        PathBar(controller: controller, path: i.path, crumbs: _crumbs(ws, i)),
      ],
    );
  }

  /// Where the issue is in the app (not its file's folders: a Triage-folder issue moved to Backlog is in Issues).
  List<Crumb> _crumbs(Workspace ws, Issue i) {
    final team = ws.team(i.teamKey);
    final project = i.projectId == null ? null : ws.project(i.projectId!);
    final section = issueSection(ws, i);
    return [
      (label: team?.name ?? i.teamKey, onTap: null),
      switch (section) {
        TriageTarget() => (label: 'Triage', onTap: () => nav.go(section)),
        TeamIssuesTarget() => (label: 'Issues', onTap: () => nav.go(section)),
        _ => (label: 'Projects', onTap: () => nav.go(section)),
      },
      if (project != null) (label: '${project.id} ${project.title}', onTap: () => nav.go(ProjectTarget(project.id))),
      (label: '${i.id} ${i.title}', onTap: null),
    ];
  }

  Widget _columns(BuildContext context, TickityThemeTokens t, Workspace ws, Issue i) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('issue-main'),
            padding: const EdgeInsets.fromLTRB(
              TickityThemeTokens.s6,
              TickityThemeTokens.s5,
              TickityThemeTokens.s6,
              TickityThemeTokens.s6,
            ),
            children: [
              _header(ws, i),
              const SizedBox(height: TickityThemeTokens.s5),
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
            padding: const EdgeInsets.all(TickityThemeTokens.s5),
            children: [_Properties(ws: ws, issue: i, onOpen: _open)],
          ),
        ),
      ],
    );
  }

  Widget _peek(BuildContext context, Workspace ws, Issue i) => ListView(
    key: const ValueKey('issue-peek'),
    padding: const EdgeInsets.all(TickityThemeTokens.s5),
    children: [
      _header(ws, i),
      const SizedBox(height: TickityThemeTokens.s4),
      _Properties(ws: ws, issue: i, onOpen: _open, compact: true),
      const SizedBox(height: TickityThemeTokens.s4),
      const TDivider(),
      const SizedBox(height: TickityThemeTokens.s4),
      _main(context, ws, i),
    ],
  );
}

class _Properties extends StatelessWidget {
  const _Properties({required this.ws, required this.issue, required this.onOpen, this.compact = false});
  final Workspace ws;
  final Issue issue;
  final ValueChanged<String> onOpen;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final i = issue;
    final n = i.note;
    final project = i.projectId == null ? null : ws.project(i.projectId!);
    final parent = i.parent == null ? null : ws.index.resolveIssue(i.parent!, i.teamKey, fromPath: i.path);
    final live = isClaimLive(ws, i, DateTime.now());
    String show(Object? v) => switch (v) {
      final List<Object?> l => l.join(', '),
      null => '—',
      _ => '$v',
    };
    final blockers = ws.index.blockers(i);
    final template = project?.template?.properties ?? const <PropertySpec>[];
    final extraKeys = <String>{for (final p in template) p.key, for (final k in n.fields.keys) k}
      ..removeAll(_shownKeys);
    // (label, property key it edits or null, value)
    final rows = <(String, String?, Widget)>[
      (
        'Status',
        'status',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            StatusIcon(i.status),
            const SizedBox(width: TickityThemeTokens.s3),
            TText(i.status),
          ],
        ),
      ),
      (
        'Priority',
        'priority',
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            PriorityIcon(i.priority),
            const SizedBox(width: TickityThemeTokens.s3),
            TText(i.priority >= 0 && i.priority < 5 ? _priorityNames[i.priority] : '${i.priority}'),
          ],
        ),
      ),
      if (project != null) ('Project', 'move', TText('${project.id} ${project.title}')),
      if (i.inTriage) ('Triage', 'move', TText(ws.team(i.teamKey)?.name ?? i.teamKey)),
      (
        'Milestone',
        'milestone',
        TText(i.milestone == null ? '—' : project?.milestones[i.milestone]?.title ?? i.milestone!),
      ),
      (
        'Labels',
        'labels',
        i.labels.isEmpty
            ? const TText('—')
            : Wrap(
                spacing: TickityThemeTokens.s2,
                runSpacing: TickityThemeTokens.s2,
                children: [for (final l in i.labels) TChip(l)],
              ),
      ),
      (
        'Parent',
        'parent',
        i.parent == null
            ? const TText('—')
            : parent == null
            ? TText(i.parent!, color: t.danger)
            : TText('${parent.id} ${parent.title}', maxLines: 2),
      ),
      ('Blocked by', 'blocked_by', TText(blockers.isEmpty ? '—' : blockers.map((b) => b.id).join(', '), maxLines: 2)),
      (
        'Waiting on',
        'waiting_on',
        TText(i.waitingOn.isEmpty ? '—' : i.waitingOn.join(', '), color: i.waitingOn.isEmpty ? null : t.warning),
      ),
      if (i.claim != null)
        (
          'Claim',
          null,
          TText(
            '${i.claim!.by} · ${i.claim!.atRaw}${live ? '' : ' (stale)'}',
            color: live ? t.accent : t.textDim,
            maxLines: null,
          ),
        ),
      for (final key in extraKeys) (key, key, TText(n.fields.containsKey(key) ? show(n[key]) : '—', maxLines: null)),
      ('Created', null, TText(n.string('created') ?? '—')),
      ('Updated', null, TText(n.string('updated') ?? '—')),
    ];
    Widget value(String? key, Widget w) => key == null ? w : editable(context, i.id, key, w);
    if (compact) {
      return Wrap(
        spacing: TickityThemeTokens.s5,
        runSpacing: TickityThemeTokens.s3,
        children: [
          for (final (label, key, w) in rows.take(5))
            value(
              key,
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TText('$label ', kind: TextKind.small),
                  w,
                ],
              ),
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (label, key, w) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: TickityThemeTokens.s4),
            child: value(
              key,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TText(label, kind: TextKind.small),
                  const SizedBox(height: TickityThemeTokens.s2),
                  w,
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Sub-issues, blockers and the issues this one blocks (UX-5).
class _Relations extends StatelessWidget {
  const _Relations({required this.ws, required this.issue, required this.onOpen});
  final Workspace ws;
  final Issue issue;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final i = issue;
    final children = [for (final id in ws.index.children(i.id)) ?ws.issue(id)];
    final blockers = ws.index.blockers(i);
    final unresolved = [
      for (final raw in i.blockedBy)
        if (ws.index.resolveIssue(raw, i.teamKey, fromPath: i.path) == null) raw,
    ];
    final blocks = [for (final id in ws.index.blocks(i.id)) ?ws.issue(id)];
    Widget group(String title, List<Widget> rows, {String? note}) => Padding(
      key: ValueKey('relations-$title'),
      padding: const EdgeInsets.only(top: TickityThemeTokens.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TText(title, kind: TextKind.heading),
              if (note != null) ...[const SizedBox(width: TickityThemeTokens.s3), TText(note, kind: TextKind.small)],
            ],
          ),
          const SizedBox(height: TickityThemeTokens.s3),
          ...rows,
        ],
      ),
    );
    final done = children.where((c) => isResolved(ws, c)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (children.isNotEmpty)
          group('Sub-issues', [
            for (final c in children) _IssueLink(issue: c, onOpen: onOpen),
          ], note: '$done/${children.length}'),
        if (blockers.isNotEmpty || unresolved.isNotEmpty)
          group('Blocked by', [
            for (final b in blockers) _IssueLink(issue: b, onOpen: onOpen),
            for (final raw in unresolved) TText('$raw (not found)', color: t.danger),
          ]),
        if (blocks.isNotEmpty) group('Blocks', [for (final b in blocks) _IssueLink(issue: b, onOpen: onOpen)]),
      ],
    );
  }
}

class _IssueLink extends StatelessWidget {
  const _IssueLink({required this.issue, required this.onOpen});
  final Issue issue;
  final ValueChanged<String> onOpen;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: ValueKey('open-${issue.id}'),
    onTap: () => onOpen(issue.id),
    child: MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
        child: Row(
          children: [
            StatusIcon(issue.status),
            const SizedBox(width: TickityThemeTokens.s3),
            TText(issue.id, kind: TextKind.mono),
            const SizedBox(width: TickityThemeTokens.s3),
            Flexible(child: TText(issue.title)),
          ],
        ),
      ),
    ),
  );
}

/// The Log as Activity (UX-5): date, author (an agent badge for agents), session, text.
class _Activity extends StatelessWidget {
  const _Activity({required this.ws, required this.issue, this.onLink, this.linkable, this.onLog});
  final Workspace ws;
  final Issue issue;
  final ValueChanged<String>? onLog;
  final ValueChanged<String>? onLink;
  final bool Function(String target)? linkable;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final team = ws.team(issue.teamKey);
    final log = issue.note.log;
    return Column(
      key: const ValueKey('activity'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TText('Activity', kind: TextKind.heading),
        const SizedBox(height: TickityThemeTokens.s3),
        if (log.isEmpty) const TText('No Log lines yet', kind: TextKind.dim),
        for (final e in log)
          Padding(
            padding: const EdgeInsets.only(bottom: TickityThemeTokens.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: TickityThemeTokens.s3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TText(e.date, kind: TextKind.small),
                    _author(t, team, e.author),
                    if (e.session != null) TChip('session ${e.session}'),
                  ],
                ),
                const SizedBox(height: TickityThemeTokens.s2),
                MarkdownInline(e.text, onLink: onLink, linkable: linkable),
              ],
            ),
          ),
        if (onLog != null)
          _SubmitField(key: const ValueKey('log-composer'), placeholder: 'Add to the Log…', onSubmit: onLog!),
      ],
    );
  }

  Widget _author(TickityThemeTokens t, Team? team, String? author) {
    final who = author ?? team?.lead ?? 'lead';
    final agent = author == 'agent' || (team?.agents.contains(author) ?? false);
    return TChip(agent ? '⚙ $who' : who, color: agent ? t.info : null);
  }
}

/// A criteria section's other text: [text] without its criterion lines and their indented continuations.
String withoutCriteria(String text) {
  final out = <String>[];
  var inCriterion = false;
  for (final l in text.split('\n')) {
    if (RegExp(r'^\s*[-*+] \[[ xX]\]').hasMatch(l)) {
      inCriterion = true;
      continue;
    }
    if (inCriterion && l.startsWith(RegExp(r'\s{2,}\S'))) continue;
    inCriterion = false;
    out.add(l);
  }
  return out.join('\n');
}

/// The body split at `## ` headings (outside fences): (heading or null for the text before the first, its text).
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

/// A criteria section (PRD ED-3, ED-9): a click toggles a criterion (that line only); the field appends one.
class _Criteria extends StatelessWidget {
  const _Criteria({required this.controller, required this.issue, required this.section, required this.addField});
  final WorkspaceController controller;
  final Issue issue;
  final String section;
  final bool addField;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final crit = [
      for (final (k, c) in issue.note.criteria.indexed)
        if (c.section == section) (k, c),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, c) in crit)
          GestureDetector(
            key: ValueKey('criterion-$k'),
            behavior: HitTestBehavior.opaque,
            onTap: () => controller.apply(ToggleCriterion(issue.id, k, !c.checked)),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Padding(
                padding: const EdgeInsets.only(bottom: TickityThemeTokens.s2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: TickityThemeTokens.s3),
                      child: TaskCheckBox(checked: c.checked),
                    ),
                    Expanded(
                      child: MarkdownInline(
                        c.text.replaceAll(RegExp(r'\n\s*'), ' '),
                        style: c.checked ? t.body.copyWith(color: t.textDim) : t.body,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (addField)
          Padding(
            padding: const EdgeInsets.only(top: TickityThemeTokens.s2, bottom: TickityThemeTokens.s3),
            child: _SubmitField(
              key: const ValueKey('add-criterion'),
              placeholder: 'Add a criterion…',
              onSubmit: (text) => controller.apply(AddCriterion(issue.id, text)),
            ),
          ),
      ],
    );
  }
}

/// A prose section of an issue (Why, Scope, Out of scope…): rendered, and on click its Markdown to edit in place.
/// ⌘↵ or leaving the field saves (only that section is written, [SetSection]); Esc puts it back.
class _ProseSection extends StatefulWidget {
  const _ProseSection({
    super.key,
    required this.controller,
    required this.issue,
    required this.heading,
    required this.text,
    required this.writable,
    required this.render,
  });
  final WorkspaceController controller;
  final String issue, heading, text;
  final bool writable;
  final Widget Function(String markdown) render;

  @override
  State<_ProseSection> createState() => _ProseSectionState();
}

class _ProseSectionState extends State<_ProseSection> {
  final _text = TextEditingController();
  late final _focus = FocusNode(debugLabel: 'section-${widget.heading}', onKeyEvent: _onKey);
  var _editing = false, _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _finish(save: true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    _text.text = widget.text.trim();
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _finish({required bool save}) {
    if (!_editing) return;
    setState(() => _editing = false);
    final next = _text.text.trim();
    if (save && next != widget.text.trim()) {
      widget.controller.apply(SetSection(widget.issue, widget.heading, next));
    }
    // Back to the shell's keys (J/K, Esc).
    if (_focus.hasFocus) Focus.maybeOf(context, createDependency: false)?.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _finish(save: false);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isMetaPressed) {
      _finish(save: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final empty = widget.text.trim().isEmpty;
    final Widget content;
    if (_editing) {
      content = Container(
        key: ValueKey('section-editor-${widget.heading}'),
        padding: const EdgeInsets.fromLTRB(
          TickityThemeTokens.s3,
          TickityThemeTokens.s3,
          TickityThemeTokens.s3,
          TickityThemeTokens.s2,
        ),
        decoration: BoxDecoration(
          color: t.raised,
          border: Border.all(color: t.accent),
          borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          boxShadow: [BoxShadow(color: t.accent.withValues(alpha: .18), spreadRadius: 3)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TEditable(
              controller: _text,
              focusNode: _focus,
              style: t.body.copyWith(height: 1.55),
              maxLines: null,
              minLines: 3,
            ),
            const SizedBox(height: TickityThemeTokens.s2),
            Text('Markdown · ⌘↵ or click away to save · esc to cancel', style: t.small.copyWith(color: t.textFaint)),
          ],
        ),
      );
    } else if (empty) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
        child: Text(
          widget.writable ? 'Add ${widget.heading.toLowerCase()}…' : 'Nothing yet',
          style: t.body.copyWith(color: t.textFaint),
        ),
      );
    } else {
      content = widget.render(widget.text);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.render('## ${widget.heading}'),
        if (_editing || !widget.writable)
          content
        else
          MouseRegion(
            cursor: SystemMouseCursors.text,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              key: ValueKey('section-edit-${widget.heading}'),
              behavior: HitTestBehavior.opaque,
              onTap: _start,
              child: AnimatedContainer(
                duration: TickityThemeTokens.quick,
                // The hover wash reaches a little past the text, so the text itself does not move.
                transform: Matrix4.translationValues(-TickityThemeTokens.s2, 0, 0),
                padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s2),
                decoration: BoxDecoration(
                  color: _hover ? t.hover : null,
                  borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
                ),
                child: content,
              ),
            ),
          ),
      ],
    );
  }
}

/// A one-line field that submits on Enter, clears, and keeps focus (the Log composer, add criterion).
class _SubmitField extends StatefulWidget {
  const _SubmitField({super.key, required this.placeholder, required this.onSubmit});
  final String placeholder;
  final ValueChanged<String> onSubmit;

  @override
  State<_SubmitField> createState() => _SubmitFieldState();
}

class _SubmitFieldState extends State<_SubmitField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TInput(
    controller: _text,
    focusNode: _focus,
    placeholder: widget.placeholder,
    onSubmitted: (v) {
      if (v.trim().isNotEmpty) widget.onSubmit(v.trim());
      _text.clear();
      _focus.requestFocus();
    },
  );
}

/// The title as an inline field (ED-2): Enter saves (a rename, FI-4), Esc or leaving the field cancels.
class _TitleEditor extends StatefulWidget {
  const _TitleEditor({super.key, required this.title, required this.onDone});
  final String title;
  final ValueChanged<String?> onDone;

  @override
  State<_TitleEditor> createState() => _TitleEditorState();
}

class _TitleEditorState extends State<_TitleEditor> {
  late final _text = TextEditingController(text: widget.title);
  final _focus = FocusNode(debugLabel: 'title');
  var _done = false;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: widget.title.length);
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _finish(String? title) {
    if (_done) return;
    _done = true;
    widget.onDone(title);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: (node, e) {
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
        _finish(null);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: TInput(controller: _text, focusNode: _focus, onSubmitted: _finish),
  );
}

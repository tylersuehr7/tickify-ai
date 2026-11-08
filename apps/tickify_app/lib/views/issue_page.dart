import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import '../ui/tokens.dart';
import '../ui/widgets.dart';
import 'embeds.dart';
import 'markdown_view.dart';
import 'pickers.dart';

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
          if (i.type == IssueType.epic) ...[const SizedBox(width: Tokens.s3), const TChip('epic')],
          const Spacer(),
          if (peek) ...[
            TButton('Open', kind: ButtonKind.ghost, shortcut: '↵', onPressed: () => _open(i.id)),
            TButton('Close', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: onClose),
          ],
        ],
      ),
      const SizedBox(height: Tokens.s3),
      TText(i.title, kind: TextKind.title, maxLines: null),
    ],
  );

  Widget _main(BuildContext context, Workspace ws, Issue i) {
    final body = noteBody(i.note);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (body.isNotEmpty)
          MarkdownView(
            body,
            onLink: (t) => _followLink(ws, i, t),
            linkable: (t) => _linkTarget(ws, i, t) != null,
            embed: boardEmbeds(controller, nav, fromPath: i.path),
          ),
        _Relations(ws: ws, issue: i, onOpen: _open),
        const SizedBox(height: Tokens.s5),
        _Activity(
          ws: ws,
          issue: i,
          onLink: (t) => _followLink(ws, i, t),
          linkable: (t) => _linkTarget(ws, i, t) != null,
        ),
      ],
    );
  }

  Issue? _linkTarget(Workspace ws, Issue from, String target) =>
      ws.index.resolveIssue(target, from.teamKey, fromPath: from.path);

  void _followLink(Workspace ws, Issue from, String target) {
    final to = _linkTarget(ws, from, target);
    if (to != null) _open(to.id);
  }

  Widget _page(BuildContext context, Workspace ws, Issue i) {
    final t = TickifyTheme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: ListView(
            key: const ValueKey('issue-main'),
            padding: const EdgeInsets.fromLTRB(Tokens.s6, Tokens.s5, Tokens.s6, Tokens.s6),
            children: [
              _header(ws, i),
              const SizedBox(height: Tokens.s5),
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
            padding: const EdgeInsets.all(Tokens.s5),
            children: [_Properties(ws: ws, issue: i, onOpen: _open)],
          ),
        ),
      ],
    );
  }

  Widget _peek(BuildContext context, Workspace ws, Issue i) => ListView(
    key: const ValueKey('issue-peek'),
    padding: const EdgeInsets.all(Tokens.s5),
    children: [
      _header(ws, i),
      const SizedBox(height: Tokens.s4),
      _Properties(ws: ws, issue: i, onOpen: _open, compact: true),
      const SizedBox(height: Tokens.s4),
      const TDivider(),
      const SizedBox(height: Tokens.s4),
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
            const SizedBox(width: Tokens.s3),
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
            const SizedBox(width: Tokens.s3),
            TText(i.priority >= 0 && i.priority < 5 ? _priorityNames[i.priority] : '${i.priority}'),
          ],
        ),
      ),
      if (project != null) ('Project', null, TText('${project.id} ${project.title}')),
      if (i.inTriage) ('Triage', null, TText(ws.team(i.teamKey)?.name ?? i.teamKey)),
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
            : Wrap(spacing: Tokens.s2, runSpacing: Tokens.s2, children: [for (final l in i.labels) TChip(l)]),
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
        spacing: Tokens.s5,
        runSpacing: Tokens.s3,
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
            padding: const EdgeInsets.only(bottom: Tokens.s4),
            child: value(
              key,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TText(label, kind: TextKind.small),
                  const SizedBox(height: Tokens.s2),
                  w,
                ],
              ),
            ),
          ),
        const SizedBox(height: Tokens.s4),
        TText(i.path, kind: TextKind.small, maxLines: null),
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
      padding: const EdgeInsets.only(top: Tokens.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TText(title, kind: TextKind.heading),
              if (note != null) ...[const SizedBox(width: Tokens.s3), TText(note, kind: TextKind.small)],
            ],
          ),
          const SizedBox(height: Tokens.s3),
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
        padding: const EdgeInsets.symmetric(vertical: Tokens.s2),
        child: Row(
          children: [
            StatusIcon(issue.status),
            const SizedBox(width: Tokens.s3),
            TText(issue.id, kind: TextKind.mono),
            const SizedBox(width: Tokens.s3),
            Flexible(child: TText(issue.title)),
          ],
        ),
      ),
    ),
  );
}

/// The Log as Activity (UX-5): date, author (an agent badge for agents), session, text.
class _Activity extends StatelessWidget {
  const _Activity({required this.ws, required this.issue, this.onLink, this.linkable});
  final Workspace ws;
  final Issue issue;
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
        const SizedBox(height: Tokens.s3),
        if (log.isEmpty) const TText('No Log lines yet', kind: TextKind.dim),
        for (final e in log)
          Padding(
            padding: const EdgeInsets.only(bottom: Tokens.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: Tokens.s3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TText(e.date, kind: TextKind.small),
                    _author(t, team, e.author),
                    if (e.session != null) TChip('session ${e.session}'),
                  ],
                ),
                const SizedBox(height: Tokens.s2),
                MarkdownInline(e.text, onLink: onLink, linkable: linkable),
              ],
            ),
          ),
      ],
    );
  }

  Widget _author(Tokens t, Team? team, String? author) {
    final who = author ?? team?.lead ?? 'lead';
    final agent = author == 'agent' || (team?.agents.contains(author) ?? false);
    return TChip(agent ? '⚙ $who' : who, color: agent ? t.info : null);
  }
}

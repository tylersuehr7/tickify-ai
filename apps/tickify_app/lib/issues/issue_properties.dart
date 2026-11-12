// The issue page's side panel: its properties, and its relations to other issues.
part of 'issue_page.dart';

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
            const SizedBox(width: ThemeTokens.s3),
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
            const SizedBox(width: ThemeTokens.s3),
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
            : Wrap(spacing: ThemeTokens.s2, runSpacing: ThemeTokens.s2, children: [for (final l in i.labels) TChip(l)]),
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
        spacing: ThemeTokens.s5,
        runSpacing: ThemeTokens.s3,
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
            padding: const EdgeInsets.only(bottom: ThemeTokens.s4),
            child: value(
              key,
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TText(label, kind: TextKind.small),
                  const SizedBox(height: ThemeTokens.s2),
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
      padding: const EdgeInsets.only(top: ThemeTokens.s5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              TText(title, kind: TextKind.heading),
              if (note != null) ...[const SizedBox(width: ThemeTokens.s3), TText(note, kind: TextKind.small)],
            ],
          ),
          const SizedBox(height: ThemeTokens.s3),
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
        padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
        child: Row(
          children: [
            StatusIcon(issue.status),
            const SizedBox(width: ThemeTokens.s3),
            TText(issue.id, kind: TextKind.mono),
            const SizedBox(width: ThemeTokens.s3),
            Flexible(child: TText(issue.title)),
          ],
        ),
      ),
    ),
  );
}

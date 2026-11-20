// The issue page's side panel: its properties, and its relations to other issues.
part of 'issue_page.dart';

/// The issue's properties: each one's name, then its value. A value that can change is a button ([PropertyButton],
/// the Status column's kind) that opens its picker; in a read-only workspace they are plain. [compact] (the peek
/// panel) is the first few, side by side.
class _Properties extends StatelessWidget {
  const _Properties({required this.ws, required this.issue, required this.onOpen, this.compact = false});
  final Workspace ws;
  final Issue issue;
  final ValueChanged<String> onOpen;
  final bool compact;

  /// The names' column, and a row's least height (a button's, with room to breathe).
  static const _nameWidth = 80.0, _rowHeight = 28.0;

  /// How far a button's value sits inside it (its border and padding): plain values start there too.
  static const _valueInset = ThemeTokens.s2 + 1;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final i = issue;
    final n = i.note;
    final project = i.projectId == null ? null : ws.project(i.projectId!);
    final parent = i.parent == null ? null : ws.index.resolveIssue(i.parent!, i.podKey, fromPath: i.path);
    final live = isClaimLive(ws, i, DateTime.now());
    final blockers = ws.index.blockers(i);
    final template = project?.template?.properties ?? const <PropertySpec>[];
    final extraKeys = <String>{for (final p in template) p.key, for (final k in n.fields.keys) k}
      ..removeAll(_shownKeys);
    final commands = ShellCommands.of(context);
    VoidCallback? edit(String key) =>
        ws.info.writable && commands != null ? () => commands.editProperty(i.id, key) : null;
    // A changeable value: what it shows now, or a quiet prompt ([none]) when nothing is set.
    Widget button(
      String key, {
      String? label,
      String none = 'None',
      Widget? leading,
      Widget? child,
      Color? color,
      int maxLines = 1,
    }) => PropertyButton(
      key: ValueKey('edit-$key'),
      label: child == null ? (label ?? none) : null,
      empty: child == null && label == null,
      leading: label == null && child == null ? null : leading,
      color: color,
      maxLines: maxLines,
      strong: true,
      onTap: edit(key),
      child: child,
    );
    Widget plain(String text, {Color? color, Key? key}) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: _valueInset, vertical: 3),
      child: Text(
        key: key,
        text,
        style: t.small.copyWith(fontSize: 12, color: color ?? t.textDim),
      ),
    );
    // (name, value)
    final rows = <(String, Widget)>[
      (
        'Status',
        StatusButton(key: const ValueKey('edit-status'), status: i.status, strong: true, onTap: edit('status')),
      ),
      (
        'Priority',
        button(
          'priority',
          label: i.priority == 0
              ? null
              : (i.priority > 0 && i.priority < 5 ? _priorityNames[i.priority] : '${i.priority}'),
          none: _priorityNames[0],
          leading: PriorityIcon(i.priority),
        ),
      ),
      ('Project', button('move', label: project == null ? null : '${project.id} ${project.title}', maxLines: 2)),
      (
        'Milestone',
        button('milestone', label: i.milestone == null ? null : project?.milestones[i.milestone]?.title ?? i.milestone),
      ),
      (
        'Labels',
        button(
          'labels',
          none: 'Add…',
          child: i.labels.isEmpty
              ? null
              : Wrap(
                  spacing: ThemeTokens.s2,
                  runSpacing: ThemeTokens.s2,
                  children: [for (final l in i.labels) TChip(l)],
                ),
        ),
      ),
      (
        'Parent',
        button(
          'parent',
          label: i.parent == null ? null : (parent == null ? i.parent! : '${parent.id} ${parent.title}'),
          leading: parent == null ? null : StatusIcon(parent.status),
          color: i.parent != null && parent == null ? t.danger : null,
          maxLines: 2,
        ),
      ),
      (
        'Blocked by',
        button('blocked_by', label: blockers.isEmpty ? null : blockers.map((b) => b.id).join(', '), maxLines: 2),
      ),
      (
        'Waiting on',
        button(
          'waiting_on',
          label: i.waitingOn.isEmpty ? null : waitingOnHuman,
          leading: PersonIcon(color: t.warning),
          color: t.warning,
        ),
      ),
      if (i.claim != null)
        (
          'Claim',
          plain('${i.claim!.by} · ${i.claim!.atRaw}${live ? '' : ' (stale)'}', color: live ? t.accent : t.textDim),
        ),
      for (final key in extraKeys)
        (
          key,
          button(
            key,
            label: switch (n[key]) {
              null => null,
              final List<Object?> l => l.isEmpty ? null : l.join(', '),
              final v => '$v',
            },
            none: propertyKind(ws, i, key) == PropertyKind.list ? 'Add…' : 'None',
            maxLines: 3,
          ),
        ),
      ('Created', plain(dateTimeText(n.string('created')) ?? '—', key: const ValueKey('issue-created'))),
      ('Updated', plain(dateTimeText(n.string('updated')) ?? '—', key: const ValueKey('issue-updated'))),
    ];
    if (compact) {
      return Wrap(
        spacing: ThemeTokens.s4,
        runSpacing: ThemeTokens.s2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final (name, value) in rows.take(5))
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TText(name, kind: TextKind.small),
                const SizedBox(width: ThemeTokens.s1),
                Flexible(child: value),
              ],
            ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (name, value) in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: ThemeTokens.s1),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(
                  width: _nameWidth,
                  height: _rowHeight,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TText(name, kind: TextKind.small),
                  ),
                ),
                Expanded(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: _rowHeight),
                    child: Align(alignment: Alignment.centerLeft, child: value),
                  ),
                ),
              ],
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
        if (ws.index.resolveIssue(raw, i.podKey, fromPath: i.path) == null) raw,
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

// An issue list's rows and the headings over them.
part of 'issue_list.dart';

/// One issue row in the PRD layout: priority, ID, title, labels and markers, then the columns: Status (a button that
/// changes it), milestone, criteria progress. The narrower the row, the fewer of them ([issueListColumns]).
class IssueRowView extends StatelessWidget {
  /// Creates a row.
  const IssueRowView({
    super.key,
    required this.ws,
    required this.issue,
    required this.now,
    required this.selected,
    this.checked = false,
    this.onTap,
    this.onOpen,
    this.showCreated = false,
    this.showPod = false,
    this.workspaceName = '',
  });

  /// Whether it carries its pod's mark before the ID (a list over several pods).
  final bool showPod;

  /// The workspace's name: an issue in no pod carries the workspace's mark.
  final String workspaceName;

  /// Whether it shows its creation date.
  final bool showCreated;

  /// Whether it is in the multi-selection (X).
  final bool checked;

  /// The workspace (for readiness and blockers).
  final Workspace ws;

  /// The issue.
  final Issue issue;

  /// The time (the repository's clock): a date of another year than its says which.
  final DateTime now;

  /// Whether it is selected.
  final bool selected;

  /// Click.
  final VoidCallback? onTap;

  /// Double click.
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final i = issue;
    final crit = i.note.criteria;
    final done = crit.where((c) => c.checked).length;
    final blocked = isBlocked(ws, i);
    final claimed = i.claim != null;
    final commands = ShellCommands.of(context);
    final pickStatus = ws.info.writable && commands != null ? () => commands.editProperty(i.id, 'status') : null;
    // Select on pointer down so a click doesn't wait out the double-click timeout. The status button is outside
    // these areas: a click on it changes the status and nothing else.
    Widget selects(Widget child) => Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => onTap?.call(),
      child: GestureDetector(onDoubleTap: onOpen, child: child),
    );
    return LayoutBuilder(
      builder: (context, box) {
        final cols = issueListColumns(box.maxWidth);
        return Container(
          key: ValueKey('row-${i.id}'),
          decoration: BoxDecoration(
            color: selected || checked ? t.selected : null,
            border: Border(left: BorderSide(color: checked ? t.accent : const Color(0x00000000), width: 3)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: selects(
                  Padding(
                    padding: const EdgeInsets.only(left: ThemeTokens.s6 - 3),
                    child: Row(
                      children: [
                        if (checked) ...[TText('✓', color: t.accent), const SizedBox(width: ThemeTokens.s2)],
                        PriorityIcon(i.priority),
                        const SizedBox(width: ThemeTokens.s3),
                        if (showPod) ...[
                          if (i.podKey == noPodKey)
                            WorkspaceMark(workspaceName, key: ValueKey('pod-mark-${i.id}'), size: 14)
                          else
                            PodMark(
                              key: ValueKey('pod-mark-${i.id}'),
                              name: ws.pod(i.podKey)?.name ?? i.podKey,
                              podKey: i.podKey,
                              size: 14,
                            ),
                          const SizedBox(width: ThemeTokens.s3),
                        ],
                        SizedBox(
                          width: _idWidth,
                          child: TText(i.id, kind: TextKind.mono),
                        ),
                        if (i.type == IssueType.epic) ...[const TChip('epic'), const SizedBox(width: ThemeTokens.s2)],
                        Expanded(child: TText(i.title)),
                        if (cols.labels)
                          for (final l in i.labels.take(3)) ...[const SizedBox(width: ThemeTokens.s2), TChip(l)],
                        if (blocked) ...[
                          const SizedBox(width: ThemeTokens.s3),
                          TText('blocked', kind: TextKind.small, color: t.danger),
                        ],
                        if (i.waitingOn.isNotEmpty) ...[
                          const SizedBox(width: ThemeTokens.s3),
                          PersonIcon(key: ValueKey('waiting-${i.id}'), size: 12, color: t.warning),
                          const SizedBox(width: 3),
                          TText(waitingOnHuman, kind: TextKind.small, color: t.warning),
                        ],
                        if (claimed) ...[
                          const SizedBox(width: ThemeTokens.s3),
                          TText('● ${i.claim!.by.split('/').first}', kind: TextKind.small, color: t.accent),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
              SizedBox(
                width: _statusWidth,
                child: Stack(
                  children: [
                    Positioned.fill(child: selects(const SizedBox.expand())),
                    Padding(
                      padding: const EdgeInsets.only(left: _statusInset),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: StatusButton(key: ValueKey('status-${i.id}'), status: i.status, onTap: pickStatus),
                      ),
                    ),
                  ],
                ),
              ),
              selects(
                Padding(
                  padding: const EdgeInsets.only(right: ThemeTokens.s6),
                  child: Row(
                    children: [
                      if (cols.milestone)
                        SizedBox(
                          width: _milestoneWidth,
                          child: TText(i.milestone ?? '', kind: TextKind.small),
                        ),
                      if (cols.criteria)
                        SizedBox(
                          width: _criteriaWidth,
                          child: TText(crit.isEmpty ? '' : '$done/${crit.length}', kind: TextKind.small),
                        ),
                      if (showCreated)
                        SizedBox(
                          key: ValueKey('created-${i.id}'),
                          width: _createdWidth,
                          child: Text(
                            shortDate(parseDate(i.note.string('created')), now) ?? '',
                            textAlign: TextAlign.right,
                            maxLines: 1,
                            softWrap: false,
                            style: t.small.copyWith(
                              color: t.textFaint,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

const _idWidth = 72.0, _milestoneWidth = 72.0, _criteriaWidth = 60.0, _createdWidth = 92.0;

/// The Status column, as the Library's: its width, and where the button starts in it (its glyph sits a little
/// further in, the button's own padding).
const _statusWidth = 112.0, _statusInset = ThemeTokens.s4;

/// The column headings over a list of issues, lined up with [IssueRowView]'s columns.
class _ColumnHeads extends StatelessWidget {
  const _ColumnHeads({required this.showCreated, this.showPod = false});
  final bool showCreated, showPod;

  @override
  Widget build(BuildContext context) {
    final style = ListColumnHeads.styleOf(context);
    return LayoutBuilder(
      builder: (context, box) {
        final cols = issueListColumns(box.maxWidth);
        return ListColumnHeads(
          key: const ValueKey('issue-columns'),
          children: [
            // Over the priority mark (and the pod's, when rows carry one).
            SizedBox(width: (14 + ThemeTokens.s3) * (showPod ? 2 : 1)),
            SizedBox(
              width: _idWidth,
              child: Text('ID', style: style),
            ),
            Expanded(child: Text('Title', style: style)),
            SizedBox(
              width: _statusWidth,
              // Over the status's glyph, inside its button.
              child: Padding(
                padding: const EdgeInsets.only(left: _statusInset + ThemeTokens.s2 + 1),
                child: Text('Status', style: style, maxLines: 1, softWrap: false),
              ),
            ),
            if (cols.milestone)
              SizedBox(
                width: _milestoneWidth,
                child: Text('Milestone', style: style, maxLines: 1, softWrap: false),
              ),
            if (cols.criteria)
              SizedBox(
                width: _criteriaWidth,
                child: Text('Criteria', style: style, maxLines: 1, softWrap: false),
              ),
            if (showCreated)
              SizedBox(
                width: _createdWidth,
                child: Text('Created', textAlign: TextAlign.right, style: style),
              ),
          ],
        );
      },
    );
  }
}

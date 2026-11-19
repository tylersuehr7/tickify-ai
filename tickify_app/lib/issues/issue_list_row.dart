// An issue list's rows and the headings over them.
part of 'issue_list.dart';

/// One issue row in the PRD layout: priority, ID, status, title, labels, milestone, criteria progress and markers.
class IssueRowView extends StatelessWidget {
  /// Creates a row.
  const IssueRowView({
    super.key,
    required this.ws,
    required this.issue,
    required this.selected,
    this.checked = false,
    this.onTap,
    this.onOpen,
    this.showCreated = false,
    this.showPod = false,
  });

  /// Whether it carries its pod's mark before the ID (a list over several pods).
  final bool showPod;

  /// Whether it shows its creation date.
  final bool showCreated;

  /// Whether it is in the multi-selection (X).
  final bool checked;

  /// The workspace (for readiness and blockers).
  final Workspace ws;

  /// The issue.
  final Issue issue;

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
    // Select on pointer down so a click doesn't wait out the double-click timeout.
    return Listener(
      onPointerDown: (_) => onTap?.call(),
      child: GestureDetector(
        onDoubleTap: onOpen,
        child: Container(
          key: ValueKey('row-${i.id}'),
          decoration: BoxDecoration(
            color: selected || checked ? t.selected : null,
            border: Border(left: BorderSide(color: checked ? t.accent : const Color(0x00000000), width: 3)),
          ),
          padding: const EdgeInsets.only(left: ThemeTokens.s6 - 3, right: ThemeTokens.s6),
          child: Row(
            children: [
              if (checked) ...[TText('✓', color: t.accent), const SizedBox(width: ThemeTokens.s2)],
              PriorityIcon(i.priority),
              const SizedBox(width: ThemeTokens.s3),
              if (showPod) ...[
                PodMark(
                  key: ValueKey('pod-mark-${i.id}'),
                  name: ws.pod(i.podKey)?.name ?? i.podKey,
                  podKey: i.podKey,
                  size: 14,
                ),
                const SizedBox(width: ThemeTokens.s3),
              ],
              SizedBox(width: 72, child: TText(i.id, kind: TextKind.mono)),
              StatusIcon(i.status),
              const SizedBox(width: ThemeTokens.s3),
              if (i.type == IssueType.epic) ...[const TChip('epic'), const SizedBox(width: ThemeTokens.s2)],
              Expanded(child: TText(i.title)),
              for (final l in i.labels.take(3)) ...[const SizedBox(width: ThemeTokens.s2), TChip(l)],
              if (blocked) ...[
                const SizedBox(width: ThemeTokens.s3),
                TText('blocked', kind: TextKind.small, color: t.danger),
              ],
              if (i.waitingOn.isNotEmpty) ...[
                const SizedBox(width: ThemeTokens.s3),
                TText('waiting', kind: TextKind.small, color: t.warning),
              ],
              if (claimed) ...[
                const SizedBox(width: ThemeTokens.s3),
                TText('● ${i.claim!.by.split('/').first}', kind: TextKind.small, color: t.accent),
              ],
              SizedBox(
                width: _milestoneWidth,
                child: TText(i.milestone ?? '', kind: TextKind.small),
              ),
              SizedBox(
                width: _criteriaWidth,
                child: TText(crit.isEmpty ? '' : '$done/${crit.length}', kind: TextKind.small),
              ),
              if (showCreated)
                SizedBox(
                  key: ValueKey('created-${i.id}'),
                  width: _createdWidth,
                  child: Text(
                    shortDate(parseDate(i.note.string('created')), DateTime.now()) ?? '',
                    textAlign: TextAlign.right,
                    style: t.small.copyWith(color: t.textFaint, fontFeatures: const [FontFeature.tabularFigures()]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

const _milestoneWidth = 72.0, _criteriaWidth = 60.0, _createdWidth = 92.0;

/// The column headings over a list of issues, lined up with [IssueRowView]'s columns.
class _ColumnHeads extends StatelessWidget {
  const _ColumnHeads({required this.showCreated, this.showPod = false});
  final bool showCreated, showPod;

  @override
  Widget build(BuildContext context) {
    final style = ListColumnHeads.styleOf(context);
    return ListColumnHeads(
      key: const ValueKey('issue-columns'),
      children: [
        // Over the priority mark (and the pod's, when rows carry one).
        SizedBox(width: (14 + ThemeTokens.s3) * (showPod ? 2 : 1)),
        SizedBox(width: 72, child: Text('ID', style: style)),
        const SizedBox(width: 14 + ThemeTokens.s3),
        Expanded(child: Text('Title', style: style)),
        SizedBox(
          width: _milestoneWidth,
          child: Text('Milestone', style: style),
        ),
        SizedBox(
          width: _criteriaWidth,
          child: Text('Criteria', style: style),
        ),
        if (showCreated)
          SizedBox(
            width: _createdWidth,
            child: Text('Created', textAlign: TextAlign.right, style: style),
          ),
      ],
    );
  }
}

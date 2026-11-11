import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import 'issue_query.dart';

/// The board (PRD UX-3, read-only until M5): columns by status, cards in work order.
class BoardView extends StatelessWidget {
  /// Creates the board.
  const BoardView({
    super.key,
    required this.ws,
    required this.columns,
    required this.selected,
    this.checked = const {},
    required this.onSelect,
    required this.onOpen,
    this.onDrop,
  });

  /// The workspace.
  final Workspace ws;

  /// The columns.
  final List<BoardColumn> columns;

  /// The selected issue.
  final String? selected;

  /// The multi-selection (X).
  final Set<String> checked;

  /// Click on a card.
  final ValueChanged<String> onSelect;

  /// Double click on a card.
  final ValueChanged<String> onOpen;

  /// A card dropped on another column: (issue, status). Null makes the board read-only.
  final void Function(String issue, String status)? onDrop;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.all(TickityThemeTokens.s5),
      children: [
        for (final col in columns)
          Container(
            key: ValueKey('column-${col.status}'),
            width: 280,
            margin: const EdgeInsets.only(right: TickityThemeTokens.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s3),
                  child: Row(
                    children: [
                      StatusIcon(col.status),
                      const SizedBox(width: TickityThemeTokens.s3),
                      Flexible(child: TText(col.status, kind: TextKind.heading)),
                      const SizedBox(width: TickityThemeTokens.s3),
                      TText('${col.issues.length}', kind: TextKind.small),
                    ],
                  ),
                ),
                if (!col.known)
                  Padding(
                    padding: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TChip('lint: status-unknown', color: t.danger),
                    ),
                  ),
                Expanded(
                  child: DragTarget<String>(
                    key: ValueKey('drop-${col.status}'),
                    onWillAcceptWithDetails: (d) => onDrop != null && ws.issue(d.data)?.status != col.status,
                    onAcceptWithDetails: (d) => onDrop!(d.data, col.status),
                    builder: (context, candidates, _) => Container(
                      decoration: BoxDecoration(
                        color: candidates.isNotEmpty ? t.selected.withValues(alpha: .5) : null,
                        borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                      ),
                      child: ListView.builder(
                        itemCount: col.issues.length,
                        itemBuilder: (context, k) {
                          final i = col.issues[k];
                          final card = BoardCard(
                            issue: i,
                            ws: ws,
                            selected: i.id == selected || checked.contains(i.id),
                            onTap: () => onSelect(i.id),
                            onOpen: () => onOpen(i.id),
                          );
                          if (onDrop == null) return card;
                          return Draggable<String>(
                            data: i.id,
                            feedback: SizedBox(
                              width: 260,
                              child: Opacity(
                                opacity: .9,
                                child: BoardCard(issue: i, ws: ws, selected: true),
                              ),
                            ),
                            childWhenDragging: Opacity(opacity: .35, child: card),
                            child: card,
                          );
                        },
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// A card: ID, title, priority, labels, criteria progress, claim and blocked markers.
class BoardCard extends StatelessWidget {
  /// Creates a card.
  const BoardCard({super.key, required this.issue, required this.ws, required this.selected, this.onTap, this.onOpen});

  /// The issue.
  final Issue issue;

  /// The workspace.
  final Workspace ws;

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
    // Select on pointer down so a click doesn't wait out the double-click timeout.
    return Listener(
      onPointerDown: (_) => onTap?.call(),
      child: GestureDetector(
        onDoubleTap: onOpen,
        child: Container(
          key: ValueKey('card-${i.id}'),
          margin: const EdgeInsets.only(bottom: TickityThemeTokens.s3),
          padding: const EdgeInsets.all(TickityThemeTokens.s4),
          decoration: BoxDecoration(
            color: t.raised,
            border: Border.all(color: selected ? t.accent : t.border),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TText(i.id, kind: TextKind.mono),
                  const Spacer(),
                  if (i.claim != null)
                    TText('● ${i.claim!.by.split('/').first}', kind: TextKind.small, color: t.accent),
                ],
              ),
              const SizedBox(height: TickityThemeTokens.s2),
              TText(i.title, maxLines: 2),
              const SizedBox(height: TickityThemeTokens.s3),
              Wrap(
                spacing: TickityThemeTokens.s2,
                runSpacing: TickityThemeTokens.s2,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  PriorityIcon(i.priority),
                  if (i.type == IssueType.epic) const TChip('epic'),
                  for (final l in i.labels) TChip(l),
                  if (isBlocked(ws, i)) TText('blocked', kind: TextKind.small, color: t.danger),
                  if (crit.isNotEmpty)
                    TText('${crit.where((c) => c.checked).length}/${crit.length}', kind: TextKind.small),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

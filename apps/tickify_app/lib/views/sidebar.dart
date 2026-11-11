import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../state/nav.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';

/// One sidebar row.
class SidebarEntry {
  /// Creates an entry.
  const SidebarEntry(this.label, this.target, {this.depth = 0, this.count, this.header = false, this.team});

  /// The text.
  final String label;

  /// Where it goes (null for headers that only group).
  final NavTarget? target;

  /// Indent level.
  final int depth;

  /// A count shown on the right.
  final int? count;

  /// Whether it is a group header.
  final bool header;

  /// The team it belongs to.
  final String? team;
}

/// The sidebar's rows for [ws] (PRD UX-1): the workspace, then each team with its Triage, projects and milestones.
List<SidebarEntry> sidebarEntries(Workspace ws, {int? problems}) {
  const open = {'Backlog', 'Todo', 'In Progress', 'In Review'};
  final out = <SidebarEntry>[
    SidebarEntry(ws.info.title ?? 'Workspace', const WorkspaceTarget(), header: true),
    SidebarEntry('Problems', const ProblemsTarget(), depth: 1, count: problems),
  ];
  for (final t in ws.teams.values.toList()..sort((a, b) => a.name.compareTo(b.name))) {
    out.add(SidebarEntry(t.name, null, header: true, team: t.key));
    out.add(
      SidebarEntry(
        'Triage',
        TriageTarget(t.key),
        depth: 1,
        count: ws.issues.values.where((i) => i.teamKey == t.key && i.inTriage).length,
        team: t.key,
      ),
    );
    for (final p
        in ws.projects.values.where((p) => p.teamKey == t.key).toList()..sort((a, b) => a.id.compareTo(b.id))) {
      final issues = ws.issues.values.where((i) => i.projectId == p.id).toList();
      out.add(
        SidebarEntry(
          '${p.id} ${p.title}',
          ProjectTarget(p.id),
          depth: 1,
          count: issues.where((i) => open.contains(i.status)).length,
          team: t.key,
        ),
      );
      for (final m in p.milestones.values) {
        out.add(
          SidebarEntry(
            m.title,
            MilestoneTarget(p.id, m.id),
            depth: 2,
            count: issues.where((i) => i.milestone == m.id && open.contains(i.status)).length,
            team: t.key,
          ),
        );
      }
    }
  }
  return out;
}

/// The sidebar: rows with a keyboard highlight ([highlight]) and the current target marked.
class Sidebar extends StatelessWidget {
  /// Creates the sidebar.
  const Sidebar({
    super.key,
    required this.entries,
    required this.current,
    required this.highlight,
    required this.onOpen,
  });

  /// The rows.
  final List<SidebarEntry> entries;

  /// The open target.
  final NavTarget current;

  /// The keyboard-highlighted row.
  final int highlight;

  /// Opens a row's target.
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      width: 248,
      color: t.surface,
      child: ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s3),
        itemCount: entries.length,
        itemBuilder: (context, k) {
          final e = entries[k];
          final selected = e.target != null && e.target == current;
          return GestureDetector(
            onTap: e.target == null ? null : () => onOpen(k),
            child: Container(
              key: ValueKey('sidebar-$k'),
              height: e.header ? 30 : 26,
              margin: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3),
              padding: EdgeInsets.only(
                left: TickityThemeTokens.s3 + e.depth * TickityThemeTokens.s4,
                right: TickityThemeTokens.s3,
              ),
              decoration: BoxDecoration(
                color: selected ? t.selected : (k == highlight ? t.hover : null),
                border: k == highlight ? Border.all(color: t.accent.withValues(alpha: 0.6)) : null,
                borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
              ),
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Expanded(child: TText(e.label, kind: e.header ? TextKind.heading : TextKind.body)),
                  if (e.count != null && e.count! > 0) TText('${e.count}', kind: TextKind.small),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

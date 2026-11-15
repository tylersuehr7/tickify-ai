/// Where things are in the app: the sidebar's rows, and which row a view or an issue belongs to.
library;

import 'package:tickify_core/tickify_core.dart';

import '../agents/agents_rules.dart';

import 'nav.dart';

/// One sidebar row.
class SidebarEntry {
  /// Creates an entry.
  const SidebarEntry(
    this.label,
    this.target, {
    this.depth = 0,
    this.count,
    this.header = false,
    this.team,
    this.collapsed = false,
  });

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

  /// A team's header whose rows are folded away.
  final bool collapsed;

  /// Whether the keyboard stops on it: a row that goes somewhere, or a team's header (Enter folds it).
  bool get reachable => target != null || (header && team != null);
}

/// Whether a Triage issue is in the Triage view: in the Triage status when [t] has one, else not closed.
bool inTriageView(Team t, Issue i) =>
    t.statuses.contains('Triage') ? i.status == 'Triage' : !const {'Done', 'Canceled'}.contains(i.status);

/// The sidebar's rows for [ws] (PRD UX-1): Home and the workspace's views (Agents and the Library among them), then
/// each team with its Triage, Issues, Projects and Documents. Agents counts the claims live at [now].
/// Projects and milestones are not rows: they are reached from Projects (and the palette). With [expanded], only those
/// teams show their rows.
List<SidebarEntry> sidebarEntries(Workspace ws, {int? problems, DateTime? now, Set<String>? expanded}) {
  final live = liveClaimCount(ws, now ?? DateTime.now());
  final out = <SidebarEntry>[
    const SidebarEntry('Home', WorkspaceTarget(), depth: 1),
    SidebarEntry(
      'Needs attention',
      const NeedsAttentionTarget(),
      depth: 1,
      count: ws.issues.values.where((i) => i.status == 'In Review').length,
    ),
    SidebarEntry('Agents', const AgentsTarget(), depth: 1, count: live == 0 ? null : live),
    SidebarEntry(
      'Library',
      const LibraryTarget(),
      depth: 1,
      count: ws.notes.keys.where((p) => p.startsWith('$libraryFolder/')).length,
    ),
    SidebarEntry('Problems', const ProblemsTarget(), depth: 1, count: problems),
    const SidebarEntry('Settings', SettingsTarget(), depth: 1),
  ];
  for (final t in ws.teams.values.toList()..sort((a, b) => a.name.compareTo(b.name))) {
    final triage = ws.issues.values.where((i) => i.teamKey == t.key && i.inTriage && inTriageView(t, i)).length;
    if (expanded != null && !expanded.contains(t.key)) {
      out.add(SidebarEntry(t.name, null, header: true, team: t.key, collapsed: true));
      continue;
    }
    out.add(SidebarEntry(t.name, null, header: true, team: t.key));
    final projects = ws.projects.values.where((p) => p.teamKey == t.key).toList()..sort((a, b) => a.id.compareTo(b.id));
    out.add(
      SidebarEntry(
        'Triage',
        TriageTarget(t.key),
        depth: 1,
        // As the Triage view counts: in the Triage status when the team has one, else still open.
        count: triage,
        team: t.key,
      ),
    );
    out.add(
      SidebarEntry(
        'Issues',
        TeamIssuesTarget(t.key),
        depth: 1,
        // As the Issues view opens: not in Triage, not closed.
        count: ws.issues.values
            .where((i) => i.teamKey == t.key && i.status != 'Triage' && !const {'Done', 'Canceled'}.contains(i.status))
            .length,
        team: t.key,
      ),
    );
    out.add(SidebarEntry('Projects', TeamProjectsTarget(t.key), depth: 1, count: projects.length, team: t.key));
    out.add(
      SidebarEntry(
        'Library',
        LibraryTarget(t.key),
        depth: 1,
        // Its Library's documents, and any still in its Resources/ (shown there, to move in).
        count: ws.notes.keys
            .where((p) => p.startsWith('${teamLibrary(t)}/') || p.startsWith('${t.folder}/Resources/'))
            .length,
        team: t.key,
      ),
    );
  }
  return out;
}

/// Where an issue lives in the app: its project's team's Projects; for a Triage issue, Triage while it is in the
/// Triage view, else the team's Issues (a Triage-folder issue moved on to Backlog is listed there).
NavTarget issueSection(Workspace ws, Issue i) {
  if (i.projectId != null) return TeamProjectsTarget(i.teamKey);
  final team = ws.team(i.teamKey);
  return team != null && inTriageView(team, i) ? TriageTarget(i.teamKey) : TeamIssuesTarget(i.teamKey);
}

/// The sidebar row a view belongs to: itself when it is a row, else its team's section (a project, milestone or
/// project issue → Projects; a Triage issue → Triage; a document → its Library, or Projects for a project's).
NavTarget sidebarSection(Workspace? ws, NavTarget at) {
  if (ws == null) return at;
  String? teamOfPath(String path) => ws.teams.values.where((t) => path.startsWith('${t.folder}/')).firstOrNull?.key;
  switch (at) {
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      return p == null ? at : TeamProjectsTarget(p.teamKey);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      return i == null ? at : issueSection(ws, i);
    case DocTarget(:final path) when libraryRootOf(path) == libraryFolder:
      return const LibraryTarget();
    case DocTarget(:final path):
      final team = teamOfPath(path);
      if (team == null) return at;
      final folder = ws.team(team)!.folder;
      if (path.startsWith('$folder/Templates/')) return const SettingsTarget(); // editing a template
      // Its Library's, or one still in its Resources/ (the Library shows those, to move in).
      return path.startsWith('$folder/$libraryFolder/') || path.startsWith('$folder/Resources/')
          ? LibraryTarget(team)
          : TeamProjectsTarget(team);
    default:
      return at;
  }
}

/// Where a note at [path] opens: its issue, milestone or project page, else as a doc.
NavTarget targetForPath(Workspace ws, String path) {
  switch (ws.notes[path]?.kind) {
    case NoteKind.issue:
      final i = ws.issues.values.where((i) => i.path == path).firstOrNull;
      if (i != null) return IssueTarget(i.id);
    case NoteKind.milestone:
      for (final p in ws.projects.values) {
        for (final m in p.milestones.values) {
          if (m.note.path == path) return MilestoneTarget(p.id, m.id);
        }
      }
    case NoteKind.projectReadme:
      for (final p in ws.projects.values) {
        if (p.readme.path == path) return ProjectTarget(p.id);
      }
    default:
  }
  return DocTarget(path);
}

/// The project a view belongs to (its page, a milestone, an issue in it), if any.
Project? projectInView(Workspace ws, NavTarget at) => switch (at) {
  ProjectTarget(:final project) || MilestoneTarget(:final project) => ws.project(project),
  IssueTarget(:final issue) => ws.issue(issue)?.projectId == null ? null : ws.project(ws.issue(issue)!.projectId!),
  _ => null,
};

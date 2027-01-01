/// Where things are in the app: the sidebar's rows, and which row a view or an issue belongs to.
library;

import 'package:tickify_core/tickify_core.dart';

import '../agents/agents_rules.dart';
import '../issues/issue_query.dart';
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
    this.pod,
    this.collapsed = false,
    this.tile = false,
    this.badge,
    this.quietBadge = false,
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

  /// The pod it belongs to.
  final String? pod;

  /// A pod's header whose rows are folded away.
  final bool collapsed;

  /// Whether it is one of the tiles at the top (the workspace's views: Home, Issues, Library, Agents, Needs
  /// attention), drawn as its glyph alone.
  final bool tile;

  /// What a tile's badge counts, when it has one: something waiting on a person (in review, live claims, in
  /// Triage). A tile's [count] is in its tooltip; the badge is what asks to be looked at.
  final int? badge;

  /// Whether [badge] is something to sort rather than something waiting on you (Issues in Triage): drawn as an
  /// outline, not on the accent.
  final bool quietBadge;

  /// Whether the keyboard stops on it: a row that goes somewhere, or a pod's header (Enter folds it).
  bool get reachable => target != null || (header && pod != null);
}

/// What the tile [e] says under the pointer: its name, and what it counts.
String sidebarTileTooltip(SidebarEntry e) {
  final n = e.count ?? 0, badge = e.badge ?? 0;
  return switch (e.target) {
    NeedsAttentionTarget() => n == 0 ? e.label : '${e.label} · $n in review',
    AgentsTarget() => n == 0 ? e.label : '${e.label} · $n working',
    LibraryTarget() => n == 0 ? e.label : '${e.label} · $n ${n == 1 ? 'document' : 'documents'}',
    WorkspaceIssuesTarget() =>
      n == 0 && badge == 0 ? e.label : '${e.label} · $n open${badge == 0 ? '' : ', $badge in Triage'}',
    _ => e.label,
  };
}

/// The sidebar's rows for [ws] (PRD UX-1): the workspace's views as tiles (Home, Issues, the Library, Agents and
/// Needs attention: always there, a workspace needs no pod to have issues), then each pod with its Issues, Projects and
/// Library. Settings and Problems are in the sidebar's foot. Agents counts the claims live at [now]. Projects and
/// milestones are not rows: they are reached from Projects (and the palette). With [expanded], only those pods show
/// their rows. Triage is not a place: an Issues tile or row says how many of its issues are in Triage, and the
/// list has the filter.
List<SidebarEntry> sidebarEntries(
  Workspace ws, {
  required DateTime now,
  Set<String>? expanded,
  bool libraryPods = true,
  bool libraryProjects = false,
  bool issuesPods = true,
  bool issuesProjects = true,
}) {
  final live = liveClaimCount(ws, now);
  final review = ws.issues.values.where((i) => i.status == 'In Review').length;
  final listed = ws.issues.values.where((i) => inWorkspaceIssues(i, pods: issuesPods, projects: issuesProjects));
  final out = <SidebarEntry>[
    const SidebarEntry('Home', WorkspaceTarget(), depth: 1, tile: true),
    SidebarEntry(
      'Issues',
      const WorkspaceIssuesTarget(),
      depth: 1,
      tile: true,
      // As the list opens: what is open, of what it shows; and how many of those nobody has sorted yet.
      count: listed.where((i) => !i.isClosed).length,
      badge: listed.where((i) => i.inTriage).length,
      quietBadge: true,
    ),
    SidebarEntry(
      'Library',
      const LibraryTarget(),
      depth: 1,
      tile: true,
      // The documents the Library shows: the workspace's, and the pods' and projects' while it shows those.
      count: libraryShownCount(ws, pods: libraryPods, projects: libraryProjects),
    ),
    SidebarEntry('Agents', const AgentsTarget(), depth: 1, tile: true, count: live == 0 ? null : live, badge: live),
    SidebarEntry('Needs attention', const NeedsAttentionTarget(), depth: 1, tile: true, count: review, badge: review),
  ];
  for (final t in ws.pods.values.toList()..sort((a, b) => a.name.compareTo(b.name))) {
    if (expanded != null && !expanded.contains(t.key)) {
      out.add(SidebarEntry(t.name, null, header: true, pod: t.key, collapsed: true));
      continue;
    }
    out.add(SidebarEntry(t.name, null, header: true, pod: t.key));
    final projects = ws.projects.values.where((p) => p.podKey == t.key).toList()..sort((a, b) => a.id.compareTo(b.id));
    out.add(
      SidebarEntry(
        'Issues',
        PodIssuesTarget(t.key),
        depth: 1,
        // As the Issues view opens: what is open.
        count: ws.issues.values.where((i) => i.podKey == t.key && !i.isClosed).length,
        pod: t.key,
      ),
    );
    out.add(SidebarEntry('Projects', PodProjectsTarget(t.key), depth: 1, count: projects.length, pod: t.key));
    out.add(
      SidebarEntry(
        'Library',
        LibraryTarget(t.key),
        depth: 1,
        count: ws.notes.keys.where((p) => p.startsWith('${podLibrary(t)}/')).length,
        pod: t.key,
      ),
    );
  }
  return out;
}

/// Where an issue lives in the app: its project's pod's Projects; its pod's Issues when it is in no project; the
/// workspace's Issues when it is in no pod.
NavTarget issueSection(Workspace ws, Issue i) {
  if (i.projectId != null) return PodProjectsTarget(i.podKey);
  return i.podKey == noPodKey ? const WorkspaceIssuesTarget() : PodIssuesTarget(i.podKey);
}

/// The sidebar row a view belongs to: itself when it is a row, else its pod's section (a project, milestone or
/// project issue → Projects; an issue in no project → Issues; a document → its Library, or Projects for a
/// project's).
NavTarget sidebarSection(Workspace? ws, NavTarget at) {
  if (ws == null) return at;
  String? podOfPath(String path) => ws.pods.values.where((t) => path.startsWith('${t.folder}/')).firstOrNull?.key;
  switch (at) {
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      return p == null ? at : PodProjectsTarget(p.podKey);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      return i == null ? at : issueSection(ws, i);
    case DocTarget(:final path) when libraryRootOf(path) == libraryFolder:
      return const LibraryTarget();
    case DocTarget(:final path) when path.startsWith('$templatesFolder/'):
      return const SettingsTarget(); // editing a template
    case DocTarget(:final path):
      final pod = podOfPath(path);
      if (pod == null) return at;
      final folder = ws.pod(pod)!.folder;
      return path.startsWith('$folder/$libraryFolder/') ? LibraryTarget(pod) : PodProjectsTarget(pod);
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

/// What a link to [target] that has no alias reads as (format/v2.md F-31: links are written by ID, never by name):
/// an issue's ID and title, a milestone's `M<n> <name>`, a project's ID and title, a pod's name. Null for anything
/// else (a document reads as its name already).
String? linkTitle(Workspace ws, String target) {
  final name = target.split('#').first.trim();
  final issue = ws.issues[name];
  if (issue != null) return '${issue.id} ${issue.title}';
  final r = ws.resolver.resolve(name);
  if (r is! Resolved) return null;
  for (final pod in ws.pods.values) {
    if (pod.readme.path == r.path) return pod.name;
  }
  for (final project in ws.projects.values) {
    if (project.readme.path == r.path) return '${project.id} ${project.title}';
    for (final m in project.milestones.values) {
      if (m.note.path == r.path) return m.title;
    }
  }
  return null;
}

/// The folder or file a view is about, workspace-relative, for its path bar: `''` (the workspace's own folder) for
/// the views that are about all of it. Null for an issue, a document and a milestone, whose pages show their file.
String? viewPath(Workspace ws, NavTarget at) => switch (at) {
  WorkspaceTarget() || NeedsAttentionTarget() || AgentsTarget() || SettingsTarget() || ProblemsTarget() => '',
  WorkspaceIssuesTarget() => '',
  PodIssuesTarget(:final pod) => ws.pod(pod)?.folder ?? '',
  PodProjectsTarget(:final pod) => ws.pod(pod) == null ? '' : '${ws.pod(pod)!.folder}/Projects',
  LibraryTarget(pod: null) => libraryFolder,
  LibraryTarget(pod: final pod?) => ws.pod(pod) == null ? libraryFolder : podLibrary(ws.pod(pod)!),
  ProjectTarget(:final project) => ws.project(project)?.folder ?? '',
  IssueTarget() || DocTarget() || MilestoneTarget() => null,
};

/// The view of [at] that is not a folder of its own, as the last step of its path bar: a pod's (or the
/// workspace's) Issues, which shows issues from several folders. Null for the views whose path says it all.
String? viewStep(NavTarget at) => switch (at) {
  PodIssuesTarget() || WorkspaceIssuesTarget() => 'Issues',
  _ => null,
};

/// The steps of a path bar for [path] (workspace-relative): the workspace's folder ([workspaceName]) when [path] is
/// it, else each folder of the path and the file, by the names they have on disk (IDs, format/v2.md F-3; a file
/// without `.md`). A step that is a view of its own says which, to go there; [targets] says so for folders the
/// page knows better. [view] is one more step, after
/// the path: the view itself, when it is not a folder ([viewStep]).
List<({String label, NavTarget? target})> pathSteps(
  Workspace? ws,
  String path, {
  required String workspaceName,
  String? view,
  Map<String, NavTarget> targets = const {},
}) {
  if (path.isEmpty) return [(label: workspaceName, target: null), if (view != null) (label: view, target: null)];
  final parts = path.split('/');
  return [
    for (var i = 0; i < parts.length; i++)
      (
        label: i == parts.length - 1 && parts[i].endsWith('.md')
            ? parts[i].substring(0, parts[i].length - 3)
            : parts[i],
        target: (i == parts.length - 1 && view == null) || ws == null
            ? null
            : targets[parts.sublist(0, i + 1).join('/')] ?? _viewOfFolder(ws, parts.sublist(0, i + 1)),
      ),
    if (view != null) (label: view, target: null),
  ];
}

/// The view that shows the folder [parts] name, if one does.
NavTarget? _viewOfFolder(Workspace ws, List<String> parts) {
  if (parts.length == 1) {
    return switch (parts[0]) {
      libraryFolder => const LibraryTarget(),
      issuesFolder => const WorkspaceIssuesTarget(),
      _ => null,
    };
  }
  if (parts[0] != podsFolder || ws.pod(parts[1]) == null) return null;
  final pod = parts[1];
  return switch (parts) {
    [_, _] => PodIssuesTarget(pod),
    [_, _, 'Issues'] => PodIssuesTarget(pod),
    [_, _, 'Projects'] => PodProjectsTarget(pod),
    [_, _, 'Library'] => LibraryTarget(pod),
    [_, _, 'Projects', final project] ||
    [_, _, 'Projects', final project, 'Issues'] when ws.project(project) != null => ProjectTarget(project),
    _ => null,
  };
}

/// How many documents the combined Library shows (its sidebar row's count): the workspace's own, the pods' with
/// [pods], and the projects' with [pods] and [projects] (a project's library shows under its pod's).
int libraryShownCount(Workspace ws, {required bool pods, required bool projects}) {
  var n = 0;
  for (final note in ws.notes.values) {
    if (note.kind != NoteKind.document) continue;
    final depth = libraryRootOf(note.path)?.split('/').length; // 1: the workspace's, 3: a pod's, 5: a project's
    if (depth == 1 || (depth == 3 && pods) || (depth == 5 && pods && projects)) n++;
  }
  return n;
}

/// What a tab showing [at] is called: the view's name (with its pod's ID, where there is one view per pod), an
/// issue's ID and title, a project's or a milestone's title, a document's name.
String tabTitle(Workspace? ws, NavTarget at) => switch (at) {
  WorkspaceTarget() => 'Home',
  NeedsAttentionTarget() => 'Needs attention',
  AgentsTarget() => 'Agents',
  ProblemsTarget() => 'Problems',
  SettingsTarget() => 'Settings',
  WorkspaceIssuesTarget() => 'Issues',
  PodIssuesTarget(:final pod) => 'Issues · $pod',
  PodProjectsTarget(:final pod) => 'Projects · $pod',
  LibraryTarget(pod: null) => 'Library',
  LibraryTarget(pod: final pod?) => 'Library · $pod',
  ProjectTarget(:final project) => ws?.project(project)?.title ?? project,
  MilestoneTarget(:final project, :final milestone) =>
    '$milestone ${ws?.project(project)?.milestones[milestone]?.title ?? project}',
  IssueTarget(:final issue) => ws?.issue(issue) == null ? issue : '$issue ${ws!.issue(issue)!.title}',
  DocTarget(:final path) => path.split('/').last.replaceFirst(RegExp(r'\.md$'), ''),
};

/// [at] as one line of text, to hand to another window (and read back with [decodeTarget]).
String encodeTarget(NavTarget at) => switch (at) {
  WorkspaceTarget() => 'home',
  NeedsAttentionTarget() => 'attention',
  AgentsTarget() => 'agents',
  ProblemsTarget() => 'problems',
  SettingsTarget() => 'settings',
  WorkspaceIssuesTarget() => 'issues',
  PodIssuesTarget(:final pod) => 'issues:$pod',
  PodProjectsTarget(:final pod) => 'projects:$pod',
  LibraryTarget(:final pod) => pod == null ? 'library' : 'library:$pod',
  ProjectTarget(:final project) => 'project:$project',
  MilestoneTarget(:final project, :final milestone) => 'milestone:$project/$milestone',
  IssueTarget(:final issue) => 'issue:$issue',
  DocTarget(:final path) => 'doc:$path',
};

/// The target [text] names ([encodeTarget]); null when it names none.
NavTarget? decodeTarget(String text) {
  final at = text.indexOf(':');
  final kind = at < 0 ? text : text.substring(0, at), rest = at < 0 ? '' : text.substring(at + 1);
  if (at >= 0 && rest.isEmpty) return null;
  return switch (kind) {
    'home' => const WorkspaceTarget(),
    'attention' => const NeedsAttentionTarget(),
    'agents' => const AgentsTarget(),
    'problems' => const ProblemsTarget(),
    'settings' => const SettingsTarget(),
    'library' => rest.isEmpty ? const LibraryTarget() : LibraryTarget(rest),
    'issues' => rest.isEmpty ? const WorkspaceIssuesTarget() : PodIssuesTarget(rest),
    'projects' when rest.isNotEmpty => PodProjectsTarget(rest),
    'project' when rest.isNotEmpty => ProjectTarget(rest),
    'issue' when rest.isNotEmpty => IssueTarget(rest),
    'doc' when rest.isNotEmpty => DocTarget(rest),
    'milestone' when rest.contains('/') => MilestoneTarget(
      rest.substring(0, rest.lastIndexOf('/')),
      rest.substring(rest.lastIndexOf('/') + 1),
    ),
    _ => null,
  };
}

/// Whether [at] is somewhere in [ws]: its pod, project, milestone, issue or note exists. A tab (or a window) asked
/// to show what is not there shows Home instead.
bool targetExists(Workspace ws, NavTarget at) => switch (at) {
  PodIssuesTarget(:final pod) || PodProjectsTarget(:final pod) => ws.pods.containsKey(pod),
  LibraryTarget(:final pod) => pod == null || ws.pods.containsKey(pod),
  ProjectTarget(:final project) => ws.project(project) != null,
  MilestoneTarget(:final project, :final milestone) => ws.project(project)?.milestones[milestone] != null,
  IssueTarget(:final issue) => ws.issue(issue) != null,
  DocTarget(:final path) => ws.notes.containsKey(path),
  _ => true,
};

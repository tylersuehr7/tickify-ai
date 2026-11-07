import 'format.dart';
import 'io.dart';
import 'links.dart';
import 'model.dart';
import 'note.dart';
import 'parse.dart';
import 'problem.dart';

final _issueId = RegExp(r'^([A-Z]{2,6})-(\d{3,})$');
final _projectFolder = RegExp(r'^(P-([A-Z]{2,6})-\d{3,}) (.+)$');
final _milestoneId = RegExp(r'^M(\d+)$');

/// A whole workspace: typed teams, projects, milestones and issues, with every derived relationship (TDP TD-3).
/// Immutable; [withText] returns an updated copy.
final class Workspace {
  Workspace._(this.notes, this.otherPaths) {
    _build();
  }

  /// Every parsed Markdown note by path (templates included; boards and attachments are in [otherPaths]).
  final Map<String, Note> notes;

  /// Boards and attachments: listed, linkable, not parsed as Markdown (F-4, F-32).
  final List<String> otherPaths;

  /// The workspace README's facts and writability.
  late final WorkspaceInfo info;

  /// Teams by key.
  late final Map<String, Team> teams;

  /// Projects by ID.
  late final Map<String, Project> projects;

  /// Issues by ID.
  late final Map<String, Issue> issues;

  /// Link resolution over every path and alias (F-30).
  late final LinkResolver resolver;

  /// Derived relationships.
  late final Index index;

  /// Parse problems plus loading problems. Lint adds the rest.
  late final List<Problem> problems;

  /// The workspace with [path] replaced by [text], or removed when [text] is null. Only that file is re-parsed.
  Workspace withText(String path, String? text) {
    final notes = Map.of(this.notes);
    final others = List.of(otherPaths);
    if (text == null) {
      notes.remove(path);
      others.remove(path);
    } else if (path.endsWith('.md')) {
      notes[path] = parseNote(path, text);
    } else if (!others.contains(path)) {
      others.add(path);
    }
    return Workspace._(notes, others..sort());
  }

  /// The issue with [id], or null.
  Issue? issue(String id) => issues[id];

  /// The project with [id], or null.
  Project? project(String id) => projects[id];

  /// The team with [key], or null.
  Team? team(String key) => teams[key];

  /// Issues filtered by team, project, milestone and status, in ID order.
  Iterable<Issue> issuesWhere({String? team, String? project, String? milestone, Set<String>? status}) =>
      issues.values
          .where(
            (i) =>
                (team == null || i.teamKey == team) &&
                (project == null || i.projectId == project) &&
                (milestone == null || i.milestone == milestone) &&
                (status == null || status.contains(i.status)),
          )
          .toList()
        ..sort(_byNumber);

  void _build() {
    final problems = <Problem>[for (final n in notes.values) ...n.problems];
    void problem(String code, String message, String path, {Severity severity = Severity.error}) =>
        problems.add(Problem(code, message, path: path, severity: severity));

    // Workspace (F-1, F-2).
    final root = notes['README.md'];
    if (root == null || root.kind != NoteKind.workspaceReadme) {
      info = const WorkspaceInfo(
        writable: false,
        notWritableReason: 'not a TickifyAI workspace: no README.md with type: workspace',
      );
    } else {
      final format = root.integer('format');
      info = WorkspaceInfo(
        title: root.string('title'),
        format: format,
        writable: format != null && format <= formatVersion,
        notWritableReason: format == null
            ? 'README.md has no integer format'
            : format > formatVersion
            ? 'format $format is newer than this TickifyAI supports ($formatVersion): update TickifyAI'
            : null,
      );
    }

    // Teams (F-5).
    final teams = <String, Team>{};
    final teamByFolder = <String, Team>{};
    for (final n in notes.values.where((n) => n.kind == NoteKind.teamReadme)) {
      final key = n.string('key');
      final folder = n.path.split('/').first;
      if (key == null || !RegExp(r'^[A-Z]{2,6}$').hasMatch(key)) {
        problem('team-key-invalid', 'team key must match [A-Z]{2,6}', n.path);
        continue;
      }
      if (teams.containsKey(key)) {
        problem('team-key-duplicate', 'team key $key is also used by ${teams[key]!.folder}', n.path);
        continue;
      }
      final t = Team(
        key: key,
        name: n.string('name') ?? folder,
        folder: folder,
        format: n.integer('format'),
        statuses: n.list('statuses'),
        resolvesBlockers: n.fields.containsKey('resolves_blockers')
            ? n.list('resolves_blockers')
            : const ['In Review', 'Done', 'Canceled'],
        agentForbiddenStatuses: n.fields.containsKey('agent_forbidden_statuses')
            ? n.list('agent_forbidden_statuses')
            : const ['Done'],
        claimTtlHours: (n['claim_ttl_hours'] is num) ? n['claim_ttl_hours']! as num : 8,
        labels: n.list('labels'),
        members: n.list('members'),
        agents: n.list('agents'),
        readme: n,
      );
      teams[key] = t;
      teamByFolder[folder] = t;
      if (info.format != null && t.format != info.format) {
        problem('team-format-mismatch', 'team format ${t.format} differs from the workspace\'s ${info.format}', n.path);
      }
    }
    this.teams = teams;

    // Projects (F-7, F-8, F-9).
    final projects = <String, Project>{};
    final projectByFolder = <String, Project>{};
    for (final n in notes.values.where((n) => n.kind == NoteKind.projectReadme)) {
      final parts = n.path.split('/');
      final folder = parts.sublist(0, 3).join('/');
      final m = _projectFolder.firstMatch(parts[2]);
      final team = teamByFolder[parts[0]];
      if (m == null || team == null) {
        problem('project-folder-invalid', 'project folder must be P-<KEY>-### <Name> inside a team', n.path);
        continue;
      }
      final templateNote = notes['$folder/Templates/Issue.md'];
      final milestones = <String, Milestone>{
        for (final mn in notes.values.where((x) => x.kind == NoteKind.milestone && x.path.startsWith('$folder/')))
          if (_milestoneId.firstMatch(mn.string('id') ?? '') case final mm?)
            mn.string('id')!: Milestone(
              id: mn.string('id')!,
              number: int.parse(mm[1]!),
              title: mn.string('title') ?? mn.string('id')!,
              status: mn.string('status'),
              note: mn,
            ),
      };
      final sorted = milestones.values.toList()..sort((a, b) => a.number.compareTo(b.number));
      final p = Project(
        id: m[1]!,
        title: m[3]!,
        folder: folder,
        teamKey: team.key,
        status: n.string('status'),
        lead: n.string('lead'),
        targetDate: n.string('target_date'),
        repos: n.list('repos'),
        readme: n,
        template: templateNote == null ? null : _template(templateNote),
        milestones: {for (final x in sorted) x.id: x},
        boardPath: otherPaths.contains('$folder/Board.base') ? '$folder/Board.base' : null,
      );
      if (projects.containsKey(p.id)) {
        problem('project-id-duplicate', 'project ${p.id} appears twice', n.path);
        continue;
      }
      projects[p.id] = p;
      projectByFolder[folder] = p;
    }
    this.projects = projects;

    // Issues (F-10…F-18).
    final issues = <String, Issue>{};
    for (final n in notes.values.where((n) => n.kind == NoteKind.issue)) {
      final parts = n.path.split('/');
      final team = teamByFolder[parts[0]];
      final project = parts.length == 5 ? projectByFolder[parts.sublist(0, 3).join('/')] : null;
      if (team == null || (parts.length == 5 && project == null)) {
        problem('issue-orphan', 'issue is not inside a known team and project', n.path, severity: Severity.warning);
        continue;
      }
      final id = n.string('id') ?? parts.last.split(' ').first;
      final m = _issueId.firstMatch(id);
      if (m == null) {
        problem('issue-id-invalid', 'issue id "$id" is not <KEY>-###', n.path);
        continue;
      }
      if (issues.containsKey(id)) {
        problem('issue-id-duplicate', 'issue $id also at ${issues[id]!.path}', n.path);
        continue;
      }
      final claimBy = n.string('claimed_by');
      final claimAt = n.string('claimed_at');
      issues[id] = Issue(
        id: id,
        number: int.parse(m[2]!),
        teamKey: team.key,
        projectId: project?.id,
        title: n.string('title') ?? '',
        type: n.string('type') == 'epic' ? IssueType.epic : IssueType.issue,
        status: n.string('status') ?? '',
        milestone: n.string('milestone'),
        priority: n.integer('priority') ?? 3,
        labels: n.list('labels'),
        blockedBy: n.list('blocked_by'),
        parent: n.string('parent'),
        waitingOn: n.list('waiting_on'),
        claim: claimBy == null ? null : Claim(claimBy, claimAt ?? '', DateTime.tryParse(claimAt ?? '')),
        aliases: n.list('aliases'),
        note: n,
      );
    }
    this.issues = issues;

    resolver = LinkResolver.fromNotes(notes.values, otherPaths);
    index = Index._(this);
    this.problems = problems;
  }
}

int _byNumber(Issue a, Issue b) => a.number.compareTo(b.number);

IssueTemplate _template(Note n) {
  final schema = n['schema'] is Map ? (n['schema']! as Map<Object?, Object?>) : const <Object?, Object?>{};
  PropertyType typeOf(String key, Object? v) => switch ('${schema[key]}') {
    'number' => PropertyType.number,
    'list' => PropertyType.list,
    'text' => PropertyType.text,
    _ => v is List ? PropertyType.list : (v is num ? PropertyType.number : PropertyType.text),
  };
  final lines = n.text.split('\n');
  final body = n.frontmatterEnd == null ? n.text : lines.sublist(n.frontmatterEnd! + 1).join('\n');
  return IssueTemplate(n.path, [
    for (final f in n.fields.values)
      if (f.key != 'schema') PropertySpec(f.key, typeOf(f.key, f.value), f.value),
  ], body);
}

/// Relationships derived from the issues (TDP §3.1 `index`).
final class Index {
  Index._(this._ws) {
    final byPath = {for (final i in _ws.issues.values) i.path: i};
    _byPath.addAll(byPath);
    for (final i in _ws.issues.values) {
      for (final raw in i.blockedBy) {
        final b = resolveIssue(raw, i.teamKey, fromPath: i.path);
        if (b != null) (_blocks[b.id] ??= []).add(i.id);
      }
      if (i.parent != null) {
        final p = resolveIssue(i.parent!, i.teamKey, fromPath: i.path);
        if (p != null) (_children[p.id] ??= []).add(i.id);
      }
    }
    for (final l in [..._blocks.values, ..._children.values]) {
      l.sort((a, b) => _ws.issues[a]!.number.compareTo(_ws.issues[b]!.number));
    }
  }

  final Workspace _ws;
  final _byPath = <String, Issue>{};
  final _blocks = <String, List<String>>{};
  final _children = <String, List<String>>{};

  /// The issue a link (or bare ID) points to, in team [teamKey] (F-15): resolution by F-30 first, then by the ID
  /// before the first space. Null if neither finds one in that team.
  Issue? resolveIssue(String raw, String teamKey, {String? fromPath}) {
    final target = WikiLink.parse(raw)?.target ?? raw.trim();
    final r = _ws.resolver.resolve(target);
    if (r is Resolved) {
      final i = _byPath[r.path];
      if (i != null && i.teamKey == teamKey) return i;
    }
    final i = _ws.issues[target.split(' ').first];
    return i != null && i.teamKey == teamKey ? i : null;
  }

  /// IDs of the issues that [id] blocks, in ID order.
  List<String> blocks(String id) => _blocks[id] ?? const [];

  /// IDs of [id]'s children (issues whose `parent` is it), in ID order.
  List<String> children(String id) => _children[id] ?? const [];

  /// The issues that block [i] and resolve to an issue, in ID order.
  List<Issue> blockers(Issue i) =>
      [for (final raw in i.blockedBy) ?resolveIssue(raw, i.teamKey, fromPath: i.path)]..sort(_byNumber);

  /// A project's issues in work order: by milestone number, then ID (TDP §5). With [milestone], only that milestone.
  List<Issue> workOrder(Project p, {String? milestone}) {
    final order = {for (final (k, m) in p.milestones.values.indexed) m.id: k};
    return _ws.issues.values
        .where((i) => i.projectId == p.id && (milestone == null || i.milestone == milestone))
        .toList()
      ..sort((a, b) {
        final ma = order[a.milestone] ?? 1 << 30, mb = order[b.milestone] ?? 1 << 30;
        return ma != mb ? ma.compareTo(mb) : a.number.compareTo(b.number);
      });
  }
}

/// Reads and builds a workspace (TDP §3.2 open sequence, without the cache).
Future<Workspace> loadWorkspace(VaultFs fs) async {
  final notes = <String, Note>{};
  final others = <String>[];
  for (final e in await fs.list()) {
    if (e.path.endsWith('.md')) {
      notes[e.path] = parseNote(e.path, (await fs.read(e.path))!);
    } else {
      others.add(e.path);
    }
  }
  return Workspace._(notes, others);
}

/// Builds a workspace from texts (path → text); non-`.md` paths are boards and attachments. For tests and tools.
Workspace buildWorkspace(Map<String, String> files) {
  final notes = <String, Note>{};
  final others = <String>[];
  for (final e in files.entries) {
    if (isExcludedPath(e.key)) continue;
    if (e.key.endsWith('.md')) {
      notes[e.key] = parseNote(e.key, e.value);
    } else {
      others.add(e.key);
    }
  }
  return Workspace._(notes, others..sort());
}

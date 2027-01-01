import 'format.dart';
import 'io.dart';
import 'links.dart';
import 'model.dart';
import 'note.dart';
import 'parse.dart';
import 'problem.dart';

part 'workspace_index.dart';

final _issueId = RegExp(r'^([A-Z]{2,6})-(\d{3,})$');
final _projectId = RegExp(r'^P-([A-Z]{2,6})-\d{3,}$');

/// The statuses every pod has (format/v2.md F-5): a README that lacks one is read as if it had it.
const requiredStatuses = ['Triage', 'Done', 'Canceled'];

/// [statuses] with the required ones it lacks: `Triage` first, `Done` and `Canceled` last.
List<String> withRequiredStatuses(List<String> statuses) => [
  if (!statuses.contains('Triage')) 'Triage',
  ...statuses,
  for (final s in requiredStatuses.skip(1))
    if (!statuses.contains(s)) s,
];
final _milestoneId = RegExp(r'^M(\d+)$');

/// A whole workspace: typed pods, projects, milestones and issues, with every derived relationship (TDP TD-3).
/// Immutable; [withText] returns an updated copy.
final class Workspace {
  Workspace._(this.notes, this.otherPaths, [this.unparsed = const {}, this.folders = const {}]) {
    _build();
  }

  /// A workspace from already-parsed [notes] (the app's warm open from its cache, TD-12), the other paths, and the
  /// folders that exist.
  factory Workspace.fromNotes(Map<String, Note> notes, List<String> otherPaths, {Set<String> folders = const {}}) =>
      Workspace._(notes, otherPaths, const {}, folders);

  /// Folders known to exist, empty ones included (F-33: a Library folder exists even when empty). A folder holding a
  /// file is also implied by the file's path; [hasFolder] checks both.
  final Set<String> folders;

  /// Whether the folder [path] exists: listed, or holding a file.
  bool hasFolder(String path) {
    if (folders.contains(path)) return true;
    final inside = '$path/';
    return folders.any((f) => f.startsWith(inside)) ||
        notes.keys.any((p) => p.startsWith(inside)) ||
        otherPaths.any((p) => p.startsWith(inside)) ||
        unparsed.any((p) => p.startsWith(inside));
  }

  /// The workspace with its folders replaced by [folders] (after folders are made, moved or removed).
  Workspace withFolders(Set<String> folders) => Workspace._(notes, otherPaths, unparsed, folders);

  /// Markdown files that exist but weren't parsed (scoped loads, TD-9). They still resolve links and count for IDs.
  final Set<String> unparsed;

  /// Every parsed Markdown note by path (templates included; boards and attachments are in [otherPaths]).
  final Map<String, Note> notes;

  /// Boards and attachments: listed, linkable, not parsed as Markdown (F-4, F-32).
  final List<String> otherPaths;

  /// The workspace README's facts and writability.
  late final WorkspaceInfo info;

  /// Pods by key.
  late final Map<String, Pod> pods;

  /// The workspace itself, as the owner of the issues in no pod (F-10): their statuses, labels and rules, read from
  /// the workspace README with a new pod's defaults. Not one of [pods]; [pod] gives it for [noPodKey].
  late final Pod noPod;

  /// The workspace's issue template (`.templates/Issue.md`, F-7), if it has one.
  late final IssueTemplate? issueTemplate;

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
    final unparsed = {...this.unparsed}..remove(path);
    return Workspace._(notes, others..sort(), unparsed, folders);
  }

  /// The issue with [id], or null.
  Issue? issue(String id) => issues[id];

  /// The project with [id], or null.
  Project? project(String id) => projects[id];

  /// The pod with [key], or null. [noPodKey] gives [noPod]: the workspace, for the issues in no pod.
  Pod? pod(String key) => key == noPodKey ? noPod : pods[key];

  /// Issues filtered by pod, project, milestone and status, in ID order.
  Iterable<Issue> issuesWhere({String? pod, String? project, String? milestone, Set<String>? status}) =>
      issues.values
          .where(
            (i) =>
                (pod == null || i.podKey == pod) &&
                (project == null || i.projectId == project) &&
                (milestone == null || i.milestone == milestone) &&
                (status == null || status.contains(i.status)),
          )
          .toList()
        ..sort(_byNumber);

  /// The pod (or, for the issues in no pod, the workspace) that [readme] describes: its labels, agents and rule
  /// lists, with a pod's defaults for the rules it does not name (F-5). What a pod and the workspace read
  /// differently is given.
  Pod _podFrom(
    Note readme, {
    required String key,
    required String name,
    required String folder,
    required int? format,
    required List<String> statuses,
    List<String> members = const [],
    required List<String> projectStatuses,
    List<String> projectLabels = const [],
    required List<String> documentStatuses,
    required List<String> documentFinalStatuses,
  }) => Pod(
    key: key,
    name: name,
    folder: folder,
    format: format,
    statuses: withRequiredStatuses(statuses),
    resolvesBlockers: readme.fields.containsKey('resolves_blockers')
        ? readme.list('resolves_blockers')
        : const ['In Review', 'Done', 'Canceled'],
    agentForbiddenStatuses: readme.fields.containsKey('agent_forbidden_statuses')
        ? readme.list('agent_forbidden_statuses')
        : const ['Done'],
    claimTtlHours: (readme['claim_ttl_hours'] is num) ? readme['claim_ttl_hours']! as num : 8,
    labels: readme.list('labels'),
    members: members,
    agents: readme.list('agents'),
    readme: readme,
    projectStatuses: projectStatuses,
    projectLabels: projectLabels,
    documentStatuses: documentStatuses,
    documentFinalStatuses: documentFinalStatuses,
    issueTemplate: issueTemplate,
  );

  void _build() {
    final problems = <Problem>[for (final n in notes.values) ...n.problems];
    void problem(String code, String message, String path, {Severity severity = Severity.error}) =>
        problems.add(Problem(code, message, path: path, severity: severity));

    // Workspace (F-1, F-2).
    final root = notes['README.md'];
    if (root == null || root.kind != NoteKind.workspaceReadme) {
      info = WorkspaceInfo(
        writable: false,
        notWritableReason: 'not a TickifyAI workspace: no README.md with type: workspace',
        canInitialize: root == null || root.string('type') == null,
      );
    } else {
      final format = root.integer('format');
      final documentStatuses = root.fields.containsKey('document_statuses')
          ? root.list('document_statuses')
          : defaultDocumentStatuses;
      info = WorkspaceInfo(
        title: root.string('title'),
        format: format,
        writable: format == formatVersion,
        notWritableReason: format == null
            ? 'README.md has no integer format'
            : format > formatVersion
            ? 'format $format is newer than this TickifyAI supports ($formatVersion): update TickifyAI'
            : format < formatVersion
            ? 'this workspace is format $format: convert it to format $formatVersion (tickify migrate)'
            : null,
        canInitialize: format == null,
        canConvert: format != null && format < formatVersion,
        documentStatuses: documentStatuses,
        documentFinalStatuses: root.fields.containsKey('document_final_statuses')
            ? root.list('document_final_statuses')
            : [
                for (final s in defaultDocumentFinalStatuses)
                  if (documentStatuses.contains(s)) s,
              ],
      );
    }

    // The workspace's issue template (F-7): every pod's and project's.
    final templateNote = notes['$templatesFolder/Issue.md'];
    issueTemplate = templateNote == null ? null : _template(templateNote);

    // The issues in no pod are the workspace's own (F-10): its README holds their workflow, as a pod's does.
    final own = root != null && root.kind == NoteKind.workspaceReadme ? root : parseNote('README.md', '');
    noPod = _podFrom(
      own,
      key: noPodKey,
      name: 'Workspace',
      folder: '',
      format: info.format,
      statuses: own.fields.containsKey('statuses') ? own.list('statuses') : defaultPodStatuses,
      projectStatuses: const [],
      documentStatuses: info.documentStatuses,
      documentFinalStatuses: info.documentFinalStatuses,
    );

    // Pods (F-5): the folder name is the ID.
    final pods = <String, Pod>{};
    final podByFolder = <String, Pod>{};
    for (final n in notes.values.where((n) => n.kind == NoteKind.podReadme)) {
      final folder = n.path.substring(0, n.path.lastIndexOf('/'));
      final key = folder.split('/').last;
      if (!RegExp(r'^[A-Z]{2,6}$').hasMatch(key)) {
        problem('pod-id-invalid', 'a pod\'s folder is its ID: 2–6 capital letters, not "$key"', n.path);
        continue;
      }
      if (key == noPodKey) {
        problem('pod-id-reserved', '$noPodKey is the key of the issues in no pod: a pod needs another', n.path);
        continue;
      }
      final documentStatuses = n.fields.containsKey('document_statuses')
          ? n.list('document_statuses')
          : defaultDocumentStatuses;
      final t = _podFrom(
        n,
        key: key,
        name: n.string('name') ?? key,
        folder: folder,
        format: n.integer('format'),
        statuses: n.list('statuses'),
        members: n.list('members'),
        projectStatuses: n.fields.containsKey('project_statuses') ? n.list('project_statuses') : defaultProjectStatuses,
        projectLabels: n.list('project_labels'),
        documentStatuses: documentStatuses,
        documentFinalStatuses: n.fields.containsKey('document_final_statuses')
            ? n.list('document_final_statuses')
            : [
                for (final s in defaultDocumentFinalStatuses)
                  if (documentStatuses.contains(s)) s,
              ],
      );
      pods[key] = t;
      podByFolder[folder] = t;
      if (info.format != null && t.format != info.format) {
        problem('pod-format-mismatch', 'pod format ${t.format} differs from the workspace\'s ${info.format}', n.path);
      }
    }
    this.pods = pods;

    // Projects (F-32, F-6): the folder name is the ID.
    final projects = <String, Project>{};
    final projectByFolder = <String, Project>{};
    for (final n in notes.values.where((n) => n.kind == NoteKind.projectReadme)) {
      final parts = n.path.split('/');
      final folder = parts.sublist(0, 4).join('/');
      final m = _projectId.firstMatch(parts[3]);
      final pod = podByFolder[parts.sublist(0, 2).join('/')];
      if (m == null || pod == null || m[1] != pod.key) {
        problem('project-folder-invalid', 'a project\'s folder is its ID, P-<pod>-###, inside its pod', n.path);
        continue;
      }
      final milestones = <String, Milestone>{
        for (final mn in notes.values.where((x) => x.kind == NoteKind.milestone && x.path.startsWith('$folder/')))
          if (_milestoneId.firstMatch(mn.string('id') ?? '') case final mm?)
            mn.string('id')!: Milestone(
              id: mn.string('id')!,
              number: int.parse(mm[1]!),
              title: '${mn.string('id')} ${mn.string('title') ?? ''}'.trimRight(), // as it is shown (F-27)
              note: mn,
            ),
      };
      final sorted = milestones.values.toList()..sort((a, b) => a.number.compareTo(b.number));
      final p = Project(
        id: parts[3],
        title: n.string('title') ?? parts[3],
        folder: folder,
        podKey: pod.key,
        status: n.string('status'),
        targetDate: n.string('target_date'),
        repos: n.list('repos'),
        readme: n,
        template: issueTemplate,
        labels: n.list('labels'),
        milestones: {for (final x in sorted) x.id: x},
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
      // `Issues/<ID>.md` at the root is in no pod: the workspace's own.
      final pod = parts.length == 2 ? noPod : podByFolder[parts.sublist(0, 2).join('/')];
      final project = parts.length == 6 ? projectByFolder[parts.sublist(0, 4).join('/')] : null;
      if (pod == null || (parts.length == 6 && project == null)) {
        problem('issue-orphan', 'issue is not inside a known pod and project', n.path, severity: Severity.warning);
        continue;
      }
      final id = idOfPath(n.path); // the file name is the ID (F-11)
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
        podKey: pod.key,
        projectId: project?.id,
        title: n.string('title') ?? '',
        type: n.string('type') == 'epic' ? IssueType.epic : IssueType.issue,
        status: n.string('status') ?? '',
        milestone: n.string('milestone'),
        priority: n.integer('priority') ?? 3,
        labels: n.list('labels'),
        blockedBy: n.list('blocked_by'),
        parent: n.string('parent'),
        // A person, whoever it is (F-13): names written before version 2 read as Human.
        waitingOn: n.list('waiting_on').isEmpty ? const [] : const [waitingOnHuman],
        claim: claimBy == null ? null : Claim(claimBy, claimAt ?? '', DateTime.tryParse(claimAt ?? '')),
        aliases: n.list('aliases'),
        note: n,
      );
    }
    this.issues = issues;

    resolver = LinkResolver.fromNotes(notes.values, [...otherPaths, ...unparsed]);
    index = Index._(this);
    this.problems = problems;
  }
}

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

/// Reads and builds a workspace (TDP §3.2 open sequence, without the cache).
Future<Workspace> loadWorkspace(VaultFs fs) async {
  final notes = <String, Note>{};
  final others = <String>[];
  for (final path in await fs.listPaths()) {
    if (path.endsWith('.md')) {
      final text = await fs.read(path);
      if (text != null) notes[path] = parseNote(path, text);
    } else {
      others.add(path);
    }
  }
  return Workspace._(notes, others, const {}, (await fs.listFolders()).toSet());
}

/// Builds a workspace from texts (path → text); non-`.md` paths are boards and attachments; [folders] are folders
/// that exist with nothing in them. For tests and tools.
Workspace buildWorkspace(Map<String, String> files, {Set<String> folders = const {}}) {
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
  return Workspace._(notes, others..sort(), const {}, folders);
}

/// Loads only what a command needs (TDP TD-9): every path is listed (so links resolve and IDs stay unique), but only
/// the workspace and pod READMEs, the given [projects] (README, template, milestones, issues), the issues of the
/// given [pods], and the issues named in [issues] are parsed; then the issues those reference through `blocked_by`
/// and `parent` (and their projects' READMEs and milestones). With [bodies] false, issues are read for frontmatter
/// only. With [everyIssue], every issue is parsed, for what points at an issue from anywhere (`blocked_by` crosses
/// pods, F-15): frontmatter only, but for those named in [issues].
///
/// An old ID (F-12 keeps it in the `aliases` of the issue that had it) works like the new one, in [issues] and in
/// a `blocked_by` or `parent`: when a name has no file, every issue's frontmatter is read to find whose it was,
/// and that issue is loaded as if it had been named. Nothing more is read while every name has a file.
Future<Workspace> loadScoped(
  VaultFs fs, {
  Set<String> issues = const {},
  Set<String> projects = const {},
  Set<String> pods = const {},
  bool bodies = true,
  bool everyIssue = false,
}) async {
  final paths = await fs.listPaths();
  final md = [
    for (final p in paths)
      if (p.endsWith('.md')) p,
  ];
  final others = [
    for (final p in paths)
      if (!p.endsWith('.md')) p,
  ];
  final notes = <String, Note>{};
  // The IDs named: [issues] (a link is taken for its target), and the IDs the old ones among them turn out to be.
  final named = {for (final raw in issues) (WikiLink.parse(raw)?.target ?? raw).trim()};
  final given = [...named];
  // Issues read for their frontmatter alone though [bodies] asks for more: those nothing named (with [everyIssue]),
  // and those read only to find whose an old ID was. One that is named or pointed at later is read again, in full.
  final partial = <String>{};
  Future<void> parse(String path, {bool search = false}) async {
    final isNamed = !search && (!everyIssue || named.contains(idOfPath(path)));
    final withBody = kindForPath(path) != NoteKind.issue || (bodies && isNamed);
    if (notes.containsKey(path) && !(withBody && partial.contains(path))) return;
    final text = await fs.read(path);
    if (text == null) return;
    notes[path] = parseNote(path, text, withBody: withBody);
    withBody || !bodies ? partial.remove(path) : partial.add(path);
  }

  // Phase 1: the workspace and pod READMEs.
  for (final path in md) {
    final k = kindForPath(path);
    if (k == NoteKind.workspaceReadme || k == NoteKind.podReadme || k == NoteKind.template) await parse(path);
  }
  // Phase 2: the projects, pods and issues asked for.
  final projectFolders = <String>{};
  void addProjectOf(String path) {
    final parts = path.split('/');
    if (parts.length >= 5 && parts[2] == 'Projects') projectFolders.add(parts.sublist(0, 4).join('/'));
  }

  for (final path in md) {
    final parts = path.split('/');
    if (parts.length >= 4 && parts[2] == 'Projects' && projects.contains(parts[3])) {
      projectFolders.add(parts.sublist(0, 4).join('/'));
    }
  }
  final issuePaths = [
    for (final path in md)
      if (kindForPath(path) == NoteKind.issue) path,
  ];
  for (final path in issuePaths) {
    final inProject = projectFolders.any((f) => path.startsWith('$f/'));
    // An issue at the root (`Issues/<ID>.md`) is in no pod.
    final inPod = pods.contains(path.split('/').length == 2 ? noPodKey : path.split('/')[1]);
    if (everyIssue || inProject || inPod || named.contains(idOfPath(path))) {
      await parse(path);
      addProjectOf(path);
    }
  }
  Future<void> addProjects() async {
    for (final path in md) {
      if (projectFolders.any((f) => path.startsWith('$f/')) && kindForPath(path) != NoteKind.issue) await parse(path);
    }
  }

  await addProjects();
  // Phase 3: what the loaded issues point at, and whose the old IDs are.
  Workspace build() => Workspace._(notes, others, {
    for (final p in md)
      if (!notes.containsKey(p)) p,
  });
  var ws = build();
  final pathsById = <String, List<String>>{};
  for (final path in issuePaths) {
    (pathsById[idOfPath(path)] ??= []).add(path);
  }
  // The issues asked for: what they point at is read too. A search for an old ID reads others, which are not.
  final asked = {...notes.keys};

  /// Reads what the issues asked for point at. True when one of them points at nothing that is loaded or has a
  /// file: an old ID, or a broken link.
  Future<bool> follow() async {
    var dangling = false;
    final referenced = <String>{};
    for (final i in ws.issues.values.where((i) => asked.contains(i.path))) {
      for (final raw in [...i.blockedBy, ?i.parent]) {
        final target = WikiLink.parse(raw)?.target ?? raw;
        final r = ws.resolver.resolve(target);
        final byId = pathsById[target.split(' ').first] ?? const <String>[];
        if (r is! Resolved && byId.isEmpty) dangling = true;
        for (final path in [if (r is Resolved) r.path, ...byId]) {
          if (!notes.containsKey(path) || (!everyIssue && partial.contains(path))) referenced.add(path);
        }
      }
    }
    if (referenced.isEmpty) return dangling;
    for (final path in referenced) {
      await parse(path);
      addProjectOf(path);
    }
    await addProjects();
    ws = build();
    return dangling;
  }

  final oldIds = [
    for (final id in given)
      if (!pathsById.containsKey(id)) id,
  ];
  // With [everyIssue] everything that could be pointed at is loaded already.
  final dangling = await follow() && !everyIssue;
  if (!dangling && oldIds.isEmpty) return ws;
  // A name with no file. If it is an old ID, only the issue that had it says so, in its `aliases` (F-12): every
  // issue's frontmatter is read, as a full load would, and the names are resolved again.
  if (!everyIssue) {
    for (final path in issuePaths) {
      await parse(path, search: true);
      addProjectOf(path);
    }
    await addProjects();
    ws = build();
  }
  for (final id in oldIds) {
    final now = ws.index.resolveIssue(id);
    if (now == null) continue;
    named.add(now.id);
    asked.add(now.path);
    await parse(now.path);
  }
  ws = build();
  await follow();
  return ws;
}

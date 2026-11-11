import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'picker.dart';

/// A team key suggested from [name]: the initials of several words (`Payment Gateway` → `PG`), else the first three
/// letters (`Nebula` → `NEB`), made unique among [taken] with a trailing letter. Empty when [name] has too few letters.
String suggestTeamKey(String name, Set<String> taken) {
  final words = name.toUpperCase().split(RegExp(r'[^A-Z]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  var key = words.length >= 2 ? words.take(4).map((w) => w[0]).join() : words.first;
  if (key.length > 3 && words.length < 2) key = key.substring(0, 3);
  if (key.length < 2) return '';
  var candidate = key;
  for (var k = 0; taken.contains(candidate) && k < 26; k++) {
    candidate = '${key.length >= 6 ? key.substring(0, 5) : key}${String.fromCharCode(65 + k)}';
  }
  return candidate;
}

/// The `Resources` folder a new document goes to by default from [at]: the project's, else the team's.
String? defaultDocumentFolder(Workspace ws, NavTarget at) {
  Team? team;
  switch (at) {
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      if (p != null) return '${p.folder}/Resources';
    case TeamProjectsTarget(team: final k) ||
        TeamResourcesTarget(team: final k) ||
        TriageTarget(team: final k) ||
        TeamIssuesTarget(team: final k):
      team = ws.team(k);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      final p = i?.projectId == null ? null : ws.project(i!.projectId!);
      if (p != null) return '${p.folder}/Resources';
      team = i == null ? null : ws.team(i.teamKey);
    default:
  }
  team ??= ws.teams.values.firstOrNull;
  return team == null ? null : '${team.folder}/Resources';
}

/// The shared look of the authoring dialogs: a dimmed window, a card near the top, Esc closes, ⌘↵ submits.
class DialogFrame extends StatelessWidget {
  /// Creates the frame.
  const DialogFrame({
    super.key,
    required this.title,
    required this.child,
    required this.onClose,
    this.onSubmit,
    this.width = 520,
    this.picker,
  });

  /// The small heading.
  final String title;

  /// The body.
  final Widget child;

  /// Closes it.
  final VoidCallback onClose;

  /// ⌘↵.
  final VoidCallback? onSubmit;

  /// Card width.
  final double width;

  /// A picker open over the dialog.
  final PickerSpec? picker;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: onClose,
            child: ColoredBox(color: t.bg.withValues(alpha: .6)),
          ),
        ),
        Align(
          alignment: const Alignment(0, -.5),
          child: Focus(
            onKeyEvent: (node, e) {
              if (e is! KeyDownEvent) return KeyEventResult.ignored;
              if (e.logicalKey == LogicalKeyboardKey.escape) {
                onClose();
                return KeyEventResult.handled;
              }
              if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isMetaPressed) {
                onSubmit?.call();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
            child: Container(
              width: width,
              padding: const EdgeInsets.all(TickityThemeTokens.s6 - 4),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(TickityThemeTokens.radiusCanvas),
                boxShadow: TickityThemeTokens.popoverShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: t.heading),
                  const SizedBox(height: TickityThemeTokens.s4),
                  child,
                ],
              ),
            ),
          ),
        ),
        ?picker == null
            ? null
            : Positioned.fill(
                child: Picker(key: ObjectKey(picker), spec: picker!, onClose: onClose),
              ),
      ],
    );
  }
}

/// A labelled field in a dialog.
class DialogField extends StatelessWidget {
  /// Creates the field.
  const DialogField({super.key, required this.label, required this.child, this.hint, this.error});

  /// What it is.
  final String label;

  /// The control.
  final Widget child;

  /// Help below it.
  final String? hint;

  /// A problem with it, shown instead of the hint.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: t.small.copyWith(fontWeight: FontWeight.w600)),
        const SizedBox(height: TickityThemeTokens.s2 + 1),
        child,
        if (error != null || hint != null) ...[
          const SizedBox(height: TickityThemeTokens.s2),
          Text(error ?? hint!, style: t.small.copyWith(color: error != null ? t.danger : t.textFaint)),
        ],
      ],
    );
  }
}

/// A chip that opens a picker: a label with a chevron.
class PickerChip extends StatelessWidget {
  /// Creates the chip.
  const PickerChip({super.key, required this.label, required this.onTap, this.enabled = true});

  /// The current value.
  final String label;

  /// Opens the picker.
  final VoidCallback onTap;

  /// Whether it can be tapped.
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
      child: GestureDetector(
        onTap: enabled ? onTap : null,
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: TickityThemeTokens.s4 - 1,
            vertical: TickityThemeTokens.s2 + 1,
          ),
          decoration: BoxDecoration(
            color: t.raised,
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(child: TText(label, color: enabled ? null : t.textFaint)),
              if (enabled) ...[const SizedBox(width: TickityThemeTokens.s3), TChevronDown(color: t.textFaint)],
            ],
          ),
        ),
      ),
    );
  }
}

/// The footer: an error, then Cancel and the primary action.
class _Footer extends StatelessWidget {
  const _Footer({
    required this.error,
    required this.label,
    required this.busy,
    required this.onClose,
    required this.onSubmit,
  });
  final String? error, label;
  final bool busy;
  final VoidCallback onClose, onSubmit;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (error != null) ...[
          const SizedBox(height: TickityThemeTokens.s3),
          TText(error!, color: t.danger, maxLines: 3),
        ],
        const SizedBox(height: TickityThemeTokens.s5),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            TButton('Cancel', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: onClose),
            const SizedBox(width: TickityThemeTokens.s2),
            TButton(label!, kind: ButtonKind.primary, shortcut: '↵', onPressed: busy ? null : onSubmit),
          ],
        ),
      ],
    );
  }
}

String _newId(ApplyResult r, RegExp re) {
  if (r case Applied(:final plan)) {
    for (final c in plan.changes) {
      final m = re.firstMatch(c.path);
      if (m != null) return m[1]!;
    }
  }
  return '';
}

/// New team: a name, a key, and who is on it. The key is suggested from the name until you edit it.
class NewTeamDialog extends StatefulWidget {
  /// Creates the dialog.
  const NewTeamDialog({super.key, required this.controller, required this.nav, required this.onClose});

  /// App state.
  final WorkspaceController controller;

  /// Navigation (the new team's Projects open afterwards).
  final Nav nav;

  /// Closes it.
  final VoidCallback onClose;

  @override
  State<NewTeamDialog> createState() => _NewTeamDialogState();
}

class _NewTeamDialogState extends State<NewTeamDialog> {
  final _name = TextEditingController(), _key = TextEditingController();
  final _nameFocus = FocusNode(debugLabel: 'team-name');
  var _keyEdited = false;
  String? _error;
  var _busy = false;

  Workspace get _ws => widget.controller.workspace!;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nameFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _key.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  String? get _keyProblem {
    final k = _key.text;
    if (k.isEmpty) return null;
    if (!RegExp(r'^[A-Z]{2,6}$').hasMatch(k)) return 'A key is 2–6 capital letters';
    final owner = _ws.teams[k];
    return owner == null ? null : '${owner.name} already uses $k';
  }

  Future<void> _create() async {
    final name = _name.text.trim(), key = _key.text.trim();
    if (name.isEmpty) return setState(() => _error = 'A team needs a name');
    if (key.isEmpty) return setState(() => _error = 'A team needs a key, like ${suggestTeamKey(name, {'?'})}');
    if (_busy) return;
    setState(() => _busy = true);
    // The first team, made from Home: stay there, where the welcome shows the next step.
    final welcoming = widget.controller.workspace!.teams.isEmpty && widget.nav.current is WorkspaceTarget;
    final r = await widget.controller.apply(CreateTeam(key, name));
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        widget.onClose();
        if (!welcoming) widget.nav.go(TeamProjectsTarget(key));
        widget.controller.notice.value = Notice('Created team $name. Add its first project.');
      case Rejected(:final problem):
        setState(() => _error = problem.message);
      case Conflict():
        setState(() => _error = 'The workspace changed meanwhile; try again');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final taken = _ws.teams.keys.toSet();
    return DialogFrame(
      title: 'New team',
      onClose: widget.onClose,
      onSubmit: _create,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'A team is one product or area of work. It has its own issue key, projects, triage and documents.',
            style: t.dim,
          ),
          const SizedBox(height: TickityThemeTokens.s5),
          DialogField(
            label: 'Name',
            child: TInput(
              key: const ValueKey('team-name'),
              controller: _name,
              focusNode: _nameFocus,
              placeholder: 'e.g. Payments',
              onChanged: (v) => setState(() {
                _error = null;
                if (!_keyEdited) _key.text = suggestTeamKey(v, taken);
              }),
              onSubmitted: (_) {
                _nameFocus.requestFocus();
                _create();
              },
            ),
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          DialogField(
            label: 'Key',
            hint: 'Prefixes its issues: ${_key.text.isEmpty ? 'PAY' : _key.text}-001',
            error: _keyProblem,
            child: TInput(
              key: const ValueKey('team-key'),
              controller: _key,
              placeholder: 'PAY',
              error: _keyProblem != null,
              onChanged: (v) {
                final up = v.toUpperCase();
                if (up != v) {
                  _key.value = TextEditingValue(
                    text: up,
                    selection: TextSelection.collapsed(offset: up.length),
                  );
                }
                setState(() {
                  _keyEdited = up.isNotEmpty;
                  _error = null;
                });
              },
              onSubmitted: (_) => _create(),
            ),
          ),
          _Footer(error: _error, label: 'Create team', busy: _busy, onClose: widget.onClose, onSubmit: _create),
        ],
      ),
    );
  }
}

/// New project: a title, in a team, with a status.
class NewProjectDialog extends StatefulWidget {
  /// Creates the dialog; [team] is the team it starts in.
  const NewProjectDialog({super.key, required this.controller, required this.nav, required this.onClose, this.team});

  /// App state.
  final WorkspaceController controller;

  /// Navigation (the new project opens afterwards).
  final Nav nav;

  /// Closes it.
  final VoidCallback onClose;

  /// The team to start in.
  final String? team;

  @override
  State<NewProjectDialog> createState() => _NewProjectDialogState();
}

class _NewProjectDialogState extends State<NewProjectDialog> {
  final _title = TextEditingController();
  final _focus = FocusNode(debugLabel: 'project-title');
  late String _team;
  String? _error;
  String? _status; // the team's first project status unless chosen
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.controller.workspace!;

  @override
  void initState() {
    super.initState();
    _team = widget.team != null && _ws.team(widget.team!) != null ? widget.team! : _ws.teams.keys.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  Future<void> _create() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'A project needs a title');
    if (_busy) return;
    setState(() => _busy = true);
    final r = await widget.controller.apply(CreateProject(_team, title, status: _status));
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        final id = _newId(r, RegExp(r'/(P-[A-Z]+-\d+) [^/]*/README\.md$'));
        widget.onClose();
        if (id.isNotEmpty) widget.nav.openProject(id);
        widget.controller.notice.value = Notice('Created $id $title');
      case Rejected(:final problem):
        setState(() => _error = problem.message);
      case Conflict():
        setState(() => _error = 'The workspace changed meanwhile; try again');
    }
  }

  @override
  Widget build(BuildContext context) {
    final team = _ws.team(_team)!;
    return DialogFrame(
      title: 'New project',
      onClose: _picker == null ? widget.onClose : _closePicker,
      onSubmit: _create,
      picker: _picker,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TInput(
            key: const ValueKey('project-title'),
            controller: _title,
            focusNode: _focus,
            placeholder: 'Project title, e.g. Launch v2',
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) {
              _focus.requestFocus();
              _create();
            },
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          Wrap(
            spacing: TickityThemeTokens.s2,
            runSpacing: TickityThemeTokens.s2,
            children: [
              PickerChip(
                key: const ValueKey('project-team'),
                label: team.name,
                enabled: _ws.teams.length > 1,
                onTap: () => setState(
                  () => _picker = PickerSpec(
                    title: 'Team',
                    items: () => [for (final t in _ws.teams.values) PickerItem(t.key, t.name, checked: t.key == _team)],
                    choose: (it) => setState(() {
                      _team = it.id;
                      _status = null; // statuses are the team's
                    }),
                  ),
                ),
              ),
              PickerChip(
                key: const ValueKey('project-status'),
                label: _status ?? team.projectStatuses.firstOrNull ?? 'Backlog',
                onTap: () => setState(
                  () => _picker = PickerSpec(
                    title: 'Status',
                    items: () => [
                      for (final s in team.projectStatuses)
                        PickerItem(s, s, checked: s == (_status ?? team.projectStatuses.firstOrNull)),
                    ],
                    choose: (it) => setState(() => _status = it.id),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          Text(
            'Gets an overview document, a board, and a place for issues and resources.',
            style: TickifyTheme.of(context).small.copyWith(color: TickifyTheme.of(context).textFaint),
          ),
          _Footer(error: _error, label: 'Create project', busy: _busy, onClose: widget.onClose, onSubmit: _create),
        ],
      ),
    );
  }
}

/// New document: a title and where it lives (a team's or project's Resources).
class NewDocumentDialog extends StatefulWidget {
  /// Creates the dialog; [folder] is where it starts.
  const NewDocumentDialog({super.key, required this.controller, required this.nav, required this.onClose, this.folder});

  /// App state.
  final WorkspaceController controller;

  /// Navigation (the new document opens afterwards).
  final Nav nav;

  /// Closes it.
  final VoidCallback onClose;

  /// The `Resources` folder to start in.
  final String? folder;

  @override
  State<NewDocumentDialog> createState() => _NewDocumentDialogState();
}

class _NewDocumentDialogState extends State<NewDocumentDialog> {
  final _title = TextEditingController();
  final _focus = FocusNode(debugLabel: 'doc-title');
  late String _folder;
  String? _error, _template;
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.controller.workspace!;

  /// The document templates of the team the chosen folder belongs to.
  List<Note> get _templates {
    final team = _ws.teams.values.where((t) => _folder.startsWith('${t.folder}/')).firstOrNull;
    return team == null ? const [] : documentTemplates(_ws, team.key);
  }

  /// Every place a document can go: (folder, label).
  List<(String, String)> get _places => [
    for (final t in _ws.teams.values) ...[
      ('${t.folder}/Resources', '${t.name} · Resources'),
      for (final p in _ws.projects.values.where((p) => p.teamKey == t.key))
        ('${p.folder}/Resources', '${p.id} ${p.title} · Resources'),
    ],
  ];

  @override
  void initState() {
    super.initState();
    _folder = widget.folder ?? defaultDocumentFolder(_ws, widget.nav.current) ?? _places.first.$1;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  Future<void> _create() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'A document needs a title');
    if (_busy) return;
    setState(() => _busy = true);
    final r = await widget.controller.apply(CreateDocument(_folder, title, template: _template));
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied(:final plan):
        widget.onClose();
        widget.nav.go(DocTarget(plan.changes.first.path));
      case Rejected(:final problem):
        setState(() => _error = problem.message);
      case Conflict():
        setState(() => _error = 'The workspace changed meanwhile; try again');
    }
  }

  @override
  Widget build(BuildContext context) {
    final place = _places.where((p) => p.$1 == _folder).firstOrNull?.$2 ?? _folder;
    return DialogFrame(
      title: 'New document',
      onClose: _picker == null ? widget.onClose : _closePicker,
      onSubmit: _create,
      picker: _picker,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TInput(
            key: const ValueKey('doc-title'),
            controller: _title,
            focusNode: _focus,
            placeholder: 'Title, e.g. Technical design proposal',
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) {
              _focus.requestFocus();
              _create();
            },
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          Align(
            alignment: Alignment.centerLeft,
            child: PickerChip(
              key: const ValueKey('doc-location'),
              label: place,
              onTap: () => setState(
                () => _picker = PickerSpec(
                  title: 'Location',
                  items: () => [for (final (f, l) in _places) PickerItem(f, l, checked: f == _folder)],
                  choose: (it) => setState(() {
                    _folder = it.id;
                    if (!_templates.any((n) => n.path == _template)) _template = null; // another team's
                  }),
                ),
              ),
            ),
          ),
          const SizedBox(height: TickityThemeTokens.s2),
          Align(
            alignment: Alignment.centerLeft,
            child: PickerChip(
              key: const ValueKey('doc-template'),
              label: _template == null ? 'Blank document' : 'Template: ${p.basenameWithoutExtension(_template!)}',
              enabled: _templates.isNotEmpty,
              onTap: () => setState(
                () => _picker = PickerSpec(
                  title: 'Start from',
                  items: () => [
                    PickerItem('', 'Blank document', checked: _template == null),
                    for (final n in _templates)
                      PickerItem(n.path, p.basenameWithoutExtension(n.path), checked: _template == n.path),
                  ],
                  choose: (it) => setState(() => _template = it.id.isEmpty ? null : it.id),
                ),
              ),
            ),
          ),
          _Footer(error: _error, label: 'Create document', busy: _busy, onClose: widget.onClose, onSubmit: _create),
        ],
      ),
    );
  }
}

/// New milestone: a name, a status and an optional target date, in one project.
class NewMilestoneDialog extends StatefulWidget {
  /// Creates the dialog for [project].
  const NewMilestoneDialog({
    super.key,
    required this.controller,
    required this.nav,
    required this.project,
    required this.onClose,
  });

  /// App state.
  final WorkspaceController controller;

  /// Navigation (the new milestone opens afterwards).
  final Nav nav;

  /// Project ID.
  final String project;

  /// Closes it.
  final VoidCallback onClose;

  @override
  State<NewMilestoneDialog> createState() => _NewMilestoneDialogState();
}

class _NewMilestoneDialogState extends State<NewMilestoneDialog> {
  final _name = TextEditingController(), _date = TextEditingController();
  final _focus = FocusNode(debugLabel: 'milestone-name');
  String? _chosen;
  String? _error;
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.controller.workspace!;

  /// The project's team's milestone statuses.
  List<String> get _statuses =>
      _ws.team(_ws.project(widget.project)?.teamKey ?? '')?.milestoneStatuses ?? defaultMilestoneStatuses;

  /// The chosen status, else the team's first.
  String get _status => _chosen ?? (_statuses.isEmpty ? 'Planned' : _statuses.first);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    _name.dispose();
    _date.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  String? get _dateProblem {
    final d = _date.text.trim();
    return d.isEmpty || RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(d) ? null : 'Use YYYY-MM-DD, like 2027-03-31';
  }

  Future<void> _create() async {
    final name = _name.text.trim();
    if (name.isEmpty) return setState(() => _error = 'A milestone needs a name');
    if (_dateProblem != null) return setState(() => _error = _dateProblem);
    if (_busy) return;
    setState(() => _busy = true);
    final date = _date.text.trim();
    final r = await widget.controller.apply(
      CreateMilestone(widget.project, name, status: _status, targetDate: date.isEmpty ? null : date),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        final id = _newId(r, RegExp(r'/Milestones/(M\d+) [^/]*\.md$'));
        widget.onClose();
        if (id.isNotEmpty) widget.nav.go(MilestoneTarget(widget.project, id));
        widget.controller.notice.value = Notice('Created $id $name');
      case Rejected(:final problem):
        setState(() => _error = problem.message);
      case Conflict():
        setState(() => _error = 'The workspace changed meanwhile; try again');
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = _ws.project(widget.project)!;
    return DialogFrame(
      title: 'New milestone in ${p.title}',
      onClose: _picker == null ? widget.onClose : _closePicker,
      onSubmit: _create,
      picker: _picker,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TInput(
            key: const ValueKey('milestone-name'),
            controller: _name,
            focusNode: _focus,
            placeholder: 'Name, e.g. Public beta',
            onChanged: (_) => setState(() => _error = null),
            onSubmitted: (_) {
              _focus.requestFocus();
              _create();
            },
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          Row(
            children: [
              PickerChip(
                key: const ValueKey('milestone-status'),
                label: _status,
                onTap: () => setState(
                  () => _picker = PickerSpec(
                    title: 'Status',
                    items: () => [for (final s in _statuses) PickerItem(s, s, checked: s == _status)],
                    choose: (it) => setState(() => _chosen = it.id),
                  ),
                ),
              ),
              const SizedBox(width: TickityThemeTokens.s3),
              SizedBox(
                width: 200,
                child: TInput(
                  key: const ValueKey('milestone-date'),
                  controller: _date,
                  placeholder: 'Target date (optional)',
                  error: _dateProblem != null,
                  onChanged: (_) => setState(() => _error = null),
                  onSubmitted: (_) => _create(),
                ),
              ),
            ],
          ),
          if (_dateProblem != null) ...[
            const SizedBox(height: TickityThemeTokens.s2),
            Text(_dateProblem!, style: TickifyTheme.of(context).small.copyWith(color: TickifyTheme.of(context).danger)),
          ],
          _Footer(error: _error, label: 'Create milestone', busy: _busy, onClose: widget.onClose, onSubmit: _create),
        ],
      ),
    );
  }
}

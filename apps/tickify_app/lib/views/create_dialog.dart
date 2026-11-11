import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'picker.dart';

const _priorityNames = ['No priority', 'Urgent', 'High', 'Medium', 'Low'];

/// Where a new issue goes by default: the view's project and milestone, or its team's Triage (PRD UX-7).
({String team, String? project, String? milestone}) createDefaults(Workspace ws, NavTarget at) {
  Project? p(String id) => ws.project(id);
  switch (at) {
    case MilestoneTarget(:final project, :final milestone) when p(project) != null:
      return (team: p(project)!.teamKey, project: project, milestone: milestone);
    case ProjectTarget(:final project) when p(project) != null:
      return (team: p(project)!.teamKey, project: project, milestone: null);
    case TriageTarget(:final team):
      return (team: team, project: null, milestone: null);
    case TeamIssuesTarget(:final team) when ws.team(team) != null:
      final first = ws.projects.values.where((p) => p.teamKey == team).firstOrNull;
      return (team: team, project: first?.id, milestone: null);
    case IssueTarget(:final issue) when ws.issue(issue) != null:
      final i = ws.issue(issue)!;
      return (team: i.teamKey, project: i.projectId, milestone: i.milestone);
    default:
      final first = ws.projects.values.firstOrNull;
      return first != null
          ? (team: first.teamKey, project: first.id, milestone: null)
          : (team: ws.teams.keys.first, project: null, milestone: null);
  }
}

/// The create dialog (PRD UX-7): a title, then project (or Triage), milestone, priority and labels as chips that
/// open pickers. Only what is chosen (or defaulted from the view) is sent; the template fills in the rest (F-9).
/// Enter creates and selects the new issue; Esc closes.
class CreateDialog extends StatefulWidget {
  /// Creates the dialog.
  const CreateDialog({super.key, required this.controller, required this.at, required this.onClose, this.team});

  /// App state.
  final WorkspaceController controller;

  /// The view it was opened from (for defaults).
  final NavTarget at;

  /// Closes it.
  final VoidCallback onClose;

  /// A team to start in, instead of the view's (a team's "+"): the issue starts in its Triage.
  final String? team;

  @override
  State<CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<CreateDialog> {
  final _title = TextEditingController();
  final _focus = FocusNode(debugLabel: 'create-title');
  String? _team, _project, _milestone, _error;
  int? _priority;
  final _labels = <String>[];
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.controller.workspace!;

  @override
  void initState() {
    super.initState();
    final d = createDefaults(_ws, widget.at);
    _team = widget.team ?? d.team;
    _project = widget.team == null ? d.project : null;
    _milestone = widget.team == null ? d.milestone : null;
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

  Project? get _proj => _project == null ? null : _ws.project(_project!);

  /// Opened on a team's Triage: the issue is that team's Triage issue, so there is no team, project or milestone to
  /// choose.
  bool get _triage => widget.at is TriageTarget && widget.team == null;

  void _pick(PickerSpec spec) => setState(() => _picker = spec);

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  /// Teams, or "Any team" to see every project. Another team than the project's clears the project.
  PickerSpec _teamSpec() => PickerSpec(
    title: 'Team',
    items: () => [
      PickerItem('*', 'Any team', checked: _team == null),
      for (final t in _ws.teams.values) PickerItem(t.key, t.name, checked: _team == t.key),
    ],
    choose: (it) => setState(() {
      final team = it.id == '*' ? null : it.id;
      if (team != _team) {
        _project = null;
        _milestone = null;
        _labels.clear(); // labels belong to a team
      }
      _team = team;
    }),
  );

  /// The chosen team's projects (every project when no team is chosen), or none: the team's Triage.
  PickerSpec _projectSpec() => PickerSpec(
    title: 'Project',
    items: () => [
      PickerItem('none', 'No project (Triage)', checked: _project == null),
      for (final p in _ws.projects.values)
        if (_team == null || p.teamKey == _team)
          PickerItem(
            'p:${p.id}',
            '${p.id} ${p.title}',
            detail: _team == null ? _ws.team(p.teamKey)?.name : null,
            checked: _project == p.id,
          ),
    ],
    choose: (it) => setState(() {
      final project = it.id == 'none' ? null : it.id.substring(2);
      if (project != _project) _milestone = null;
      _project = project;
      if (project != null) {
        final team = _ws.project(project)!.teamKey;
        if (team != _team) _labels.clear();
        _team = team;
      }
    }),
  );

  PickerSpec _milestoneSpec() => PickerSpec(
    title: 'Milestone',
    items: () => [
      PickerItem('none', 'Template default', checked: _milestone == null),
      for (final m in _proj?.milestones.values ?? const <Milestone>[])
        PickerItem(m.id, m.title, checked: _milestone == m.id),
    ],
    choose: (it) => setState(() => _milestone = it.id == 'none' ? null : it.id),
  );

  PickerSpec _prioritySpec() => PickerSpec(
    title: 'Priority',
    items: () => [
      for (final (n, name) in _priorityNames.indexed)
        PickerItem('$n', name, leading: PriorityIcon(n), checked: _priority == n),
    ],
    choose: (it) => setState(() => _priority = int.parse(it.id)),
  );

  PickerSpec _labelsSpec() => PickerSpec(
    title: 'Labels',
    multi: true,
    items: () => [
      for (final l in (_team == null ? null : _ws.team(_team!))?.labels ?? const <String>[])
        PickerItem(l, l, checked: _labels.contains(l)),
    ],
    choose: (it) => setState(() => it.checked ? _labels.remove(it.id) : _labels.add(it.id)),
  );

  Future<void> _create() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'A title is needed');
      return;
    }
    final team = _team;
    if (team == null) {
      setState(() => _error = 'Choose a team, or a project (which belongs to one)');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    final r = await widget.controller.apply(
      CreateIssue(
        team,
        title,
        project: _project,
        fields: {
          if (_milestone != null) 'milestone': _milestone,
          if (_priority != null) 'priority': _priority,
          if (_labels.isNotEmpty) 'labels': List.of(_labels),
        },
      ),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied(:final plan):
        final created = plan.changes.whereType<Create>().firstOrNull;
        final id = created?.path.split('/').last.split(' ').first;
        widget.onClose();
        if (id != null) {
          widget.controller.select(id);
          widget.controller.notice.value = Notice('Created $id $title');
        }
      case Rejected(:final problem):
        setState(() => _error = problem.message);
      case Conflict():
        setState(() => _error = 'The workspace changed meanwhile; try again');
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      widget.onClose();
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isMetaPressed) {
      _create();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final template = _proj?.template?.properties;
    String dflt(String key) {
      final v = template?.where((p) => p.key == key).firstOrNull?.defaultValue;
      return v == null ? '' : ' (template: ${key == 'priority' && v is int && v < 5 ? _priorityNames[v] : v})';
    }

    Widget chip(String key, String label, PickerSpec Function() spec, {bool enabled = true}) => GestureDetector(
      key: ValueKey('create-$key'),
      onTap: enabled ? () => _pick(spec()) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3, vertical: TickityThemeTokens.s2),
        decoration: BoxDecoration(
          color: t.raised,
          border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
        ),
        child: TText(label, color: enabled ? null : t.textFaint),
      ),
    );

    final teamLabel = _team == null ? 'Any team' : _ws.team(_team!)?.name ?? _team!;
    final projectLabel = _proj != null ? '${_proj!.id} ${_proj!.title}' : 'No project (Triage)';
    final milestone = _milestone == null
        ? 'Milestone${_proj == null ? ': none in Triage' : ': default${dflt('milestone')}'}'
        : _proj!.milestones[_milestone]?.title ?? _milestone!;
    final priority = _priority == null
        ? 'Priority${dflt('priority').isEmpty ? '' : ':${dflt('priority')}'}'
        : _priorityNames[_priority!];
    return Stack(
      children: [
        Positioned.fill(
          child: GestureDetector(
            onTap: widget.onClose,
            child: ColoredBox(color: t.bg.withValues(alpha: .6)),
          ),
        ),
        Align(
          alignment: const Alignment(0, -.55),
          child: Focus(
            onKeyEvent: _onKey,
            child: Container(
              key: const ValueKey('create'),
              width: 640,
              padding: const EdgeInsets.all(TickityThemeTokens.s5),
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
                  TText(_triage ? 'New issue · $teamLabel Triage' : 'New issue', kind: TextKind.small),
                  const SizedBox(height: TickityThemeTokens.s3),
                  TInput(
                    key: const ValueKey('create-title'),
                    controller: _title,
                    focusNode: _focus,
                    placeholder: 'Issue title',
                    onSubmitted: (_) {
                      _focus.requestFocus(); // a single-line field drops focus on Enter; keep it in the dialog
                      _create();
                    },
                    onChanged: (_) => setState(() => _error = null),
                  ),
                  const SizedBox(height: TickityThemeTokens.s4),
                  Wrap(
                    spacing: TickityThemeTokens.s2,
                    runSpacing: TickityThemeTokens.s2,
                    children: [
                      if (!_triage) ...[
                        chip('team', teamLabel, _teamSpec),
                        chip('project', projectLabel, _projectSpec),
                      ],
                      if (!_triage) chip('milestone', milestone, _milestoneSpec, enabled: _proj != null),
                      chip('priority', priority, _prioritySpec),
                      chip('labels', _labels.isEmpty ? 'Labels' : _labels.join(', '), _labelsSpec),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: TickityThemeTokens.s3),
                    TText(_error!, color: t.danger, maxLines: 2),
                  ],
                  const SizedBox(height: TickityThemeTokens.s4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TButton('Cancel', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: widget.onClose),
                      const SizedBox(width: TickityThemeTokens.s2),
                      TButton(
                        'Create issue',
                        kind: ButtonKind.primary,
                        shortcut: '↵',
                        onPressed: _busy ? null : _create,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
        if (_picker case final spec?)
          Positioned.fill(
            child: Picker(key: ObjectKey(spec), spec: spec, onClose: _closePicker),
          ),
      ],
    );
  }
}

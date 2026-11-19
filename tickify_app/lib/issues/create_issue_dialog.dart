import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'issue_rules.dart';

const _priorityNames = ['No priority', 'Urgent', 'High', 'Medium', 'Low'];

/// The create dialog (PRD UX-7): a title, then project (or Triage), milestone, priority and labels as chips that
/// open pickers. Only what is chosen (or defaulted from the view) is sent; the template fills in the rest (F-8).
/// Enter creates and selects the new issue; Esc closes.
class CreateDialog extends StatefulWidget {
  /// Creates the dialog.
  const CreateDialog({
    super.key,
    required this.repository,
    required this.nav,
    required this.at,
    required this.onClose,
    this.pod,
  });

  /// Navigation (the new issue is selected).
  final Nav nav;

  /// The workspace.
  final WorkspaceRepository repository;

  /// The view it was opened from (for defaults).
  final NavTarget at;

  /// Closes it.
  final VoidCallback onClose;

  /// A pod to start in, instead of the view's (a pod's "+"): the issue starts in its Triage.
  final String? pod;

  @override
  State<CreateDialog> createState() => _CreateDialogState();
}

class _CreateDialogState extends State<CreateDialog> {
  final _title = TextEditingController();
  final _focus = FocusNode(debugLabel: 'create-title');
  String? _pod, _project, _milestone, _error;
  int? _priority;
  final _labels = <String>[];
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.repository.workspace!;

  @override
  void initState() {
    super.initState();
    final d = createDefaults(_ws, widget.at);
    // From a view over every pod, no pod is implied: it starts on "Any pod", to be chosen.
    final ask = widget.pod == null && createAsksForPod(widget.at);
    _pod = ask ? null : widget.pod ?? d.pod;
    _project = widget.pod == null && !ask ? d.project : null;
    _milestone = widget.pod == null && !ask ? d.milestone : null;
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

  /// Opened on a pod's Triage: the issue is that pod's Triage issue, so there is no pod, project or milestone to
  /// choose.
  bool get _triage => widget.at is TriageTarget && widget.pod == null;

  void _pick(PickerSpec spec) => setState(() => _picker = spec);

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  /// Pods, or "Any pod" to see every project. Another pod than the project's clears the project.
  PickerSpec _podSpec() => PickerSpec(
    title: 'Pod',
    items: () => [
      PickerItem('*', 'Any pod', checked: _pod == null),
      for (final t in _ws.pods.values) PickerItem(t.key, t.name, checked: _pod == t.key),
    ],
    choose: (it) => setState(() {
      final pod = it.id == '*' ? null : it.id;
      if (pod != _pod) {
        _project = null;
        _milestone = null;
        _labels.clear(); // labels belong to a pod
      }
      _pod = pod;
    }),
  );

  /// The chosen pod's projects (every project when no pod is chosen), or none: the pod's Triage.
  PickerSpec _projectSpec() => PickerSpec(
    title: 'Project',
    items: () => [
      PickerItem('none', 'No project (Triage)', checked: _project == null),
      for (final p in _ws.projects.values)
        if (_pod == null || p.podKey == _pod)
          PickerItem(
            'p:${p.id}',
            '${p.id} ${p.title}',
            detail: _pod == null ? _ws.pod(p.podKey)?.name : null,
            checked: _project == p.id,
          ),
    ],
    choose: (it) => setState(() {
      final project = it.id == 'none' ? null : it.id.substring(2);
      if (project != _project) _milestone = null;
      _project = project;
      if (project != null) {
        final pod = _ws.project(project)!.podKey;
        if (pod != _pod) _labels.clear();
        _pod = pod;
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
      for (final l in (_pod == null ? null : _ws.pod(_pod!))?.labels ?? const <String>[])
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
    final pod = _pod;
    if (pod == null) {
      setState(() => _error = 'Choose a pod, or a project (which belongs to one)');
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    final r = await widget.repository.apply(
      CreateIssue(
        pod,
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
        final id = created?.path.split('/').last.replaceFirst('.md', '');
        widget.onClose();
        if (id != null) {
          widget.nav.selection.select(id);
          widget.repository.notice.value = Notice('Created $id $title');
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
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
        decoration: BoxDecoration(
          color: t.raised,
          border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(ThemeTokens.radius),
        ),
        child: TText(label, color: enabled ? null : t.textFaint),
      ),
    );

    final podLabel = _pod == null ? 'Any pod' : _ws.pod(_pod!)?.name ?? _pod!;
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
              padding: const EdgeInsets.all(ThemeTokens.s5),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(ThemeTokens.radiusCanvas),
                boxShadow: ThemeTokens.popoverShadow,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TText(_triage ? 'New issue · $podLabel Triage' : 'New issue', kind: TextKind.small),
                  const SizedBox(height: ThemeTokens.s3),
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
                  const SizedBox(height: ThemeTokens.s4),
                  Wrap(
                    spacing: ThemeTokens.s2,
                    runSpacing: ThemeTokens.s2,
                    children: [
                      if (!_triage) ...[chip('pod', podLabel, _podSpec), chip('project', projectLabel, _projectSpec)],
                      if (!_triage) chip('milestone', milestone, _milestoneSpec, enabled: _proj != null),
                      chip('priority', priority, _prioritySpec),
                      chip('labels', _labels.isEmpty ? 'Labels' : _labels.join(', '), _labelsSpec),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: ThemeTokens.s3),
                    TText(_error!, color: t.danger, maxLines: 2),
                  ],
                  const SizedBox(height: ThemeTokens.s4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TButton('Cancel', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: widget.onClose),
                      const SizedBox(width: ThemeTokens.s2),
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

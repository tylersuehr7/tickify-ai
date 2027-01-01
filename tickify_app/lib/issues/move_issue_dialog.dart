import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import 'issue_rules.dart';

/// Moves an issue (PRD FI-4): to another project, to a pod's own issues, or out of every pod; then the milestone and
/// parent epic there. Within its pod the ID stays; in another pod it gets that pod's next ID, and the dialog says
/// which (format/v2.md F-12). Links are rewritten by core. Enter moves, Esc closes.
class MoveDialog extends StatefulWidget {
  /// Creates the dialog for [issue].
  const MoveDialog({super.key, required this.repository, required this.issue, required this.onClose});

  /// The workspace.
  final WorkspaceRepository repository;

  /// The issue to move.
  final String issue;

  /// Closes it.
  final VoidCallback onClose;

  @override
  State<MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<MoveDialog> {
  final _focus = FocusNode(debugLabel: 'move');
  MoveDestination? _to;
  String? _milestone, _parent, _error;
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.repository.workspace!;
  Issue get _i => _ws.issue(widget.issue)!;
  String? get _project => _to?.project;
  Project? get _target => _project == null ? null : _ws.project(_project!);

  /// The epics it can have as its parent where it goes: the project's, or with no project the pod's own.
  List<Issue> get _epics => _to == null ? const [] : [...parentEpics(_ws, pod: _to!.pod, project: _project)];

  @override
  void initState() {
    super.initState();
    // Default: the nearest place (another project of its pod first), keeping the milestone if it exists there.
    _to = moveDestinations(_ws, _i).firstOrNull;
    _keepMilestone();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _keepMilestone() {
    _milestone = _target?.milestones.containsKey(_i.milestone) ?? false ? _i.milestone : null;
    _parent = null;
  }

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  void _closePicker() {
    setState(() => _picker = null);
    _focus.requestFocus();
  }

  PickerSpec _whereSpec() {
    final all = moveDestinations(_ws, _i);
    String id(MoveDestination d) => d.project == null ? 'pod:${d.pod}' : 'p:${d.project}';
    return PickerSpec(
      title: 'Move ${widget.issue} to',
      items: () => [
        for (final d in all)
          PickerItem(
            id(d),
            moveDestinationLabel(_ws, d),
            // A project says which pod it is in, when that is not the issue's own.
            detail: d.project != null && d.pod != _i.podKey
                ? _ws.pod(d.pod)?.name
                : (d.pod == noPodKey ? 'The workspace\'s own' : null),
            checked: d == _to,
          ),
      ],
      choose: (it) => setState(() {
        _to = all.firstWhere((d) => id(d) == it.id);
        _error = null;
        _keepMilestone();
      }),
    );
  }

  PickerSpec _milestoneSpec() => PickerSpec(
    title: 'Milestone',
    items: () => [
      PickerItem('none', 'No milestone', checked: _milestone == null),
      for (final m in _target?.milestones.values ?? const <Milestone>[])
        PickerItem(m.id, m.title, checked: _milestone == m.id),
    ],
    choose: (it) => setState(() => _milestone = it.id == 'none' ? null : it.id),
  );

  PickerSpec _parentSpec() => PickerSpec(
    title: 'Parent epic',
    items: () => [
      PickerItem('none', 'No parent', checked: _parent == null),
      for (final e in _epics)
        PickerItem(e.id, '${e.id} ${e.title}', leading: StatusIcon(e.status), checked: _parent == e.id),
    ],
    choose: (it) => setState(() => _parent = it.id == 'none' ? null : it.id),
  );

  Future<void> _move() async {
    final to = _to;
    if (_busy || to == null) return;
    setState(() => _busy = true);
    final r = await widget.repository.apply(
      MoveIssue(widget.issue, toPod: to.pod, toProject: to.project, milestone: _milestone, parent: _parent),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        widget.onClose();
      case Rejected(:final problem):
        setState(() => _error = problem.message);
        _focus.requestFocus();
      case Conflict():
        setState(() => _error = 'The issue changed meanwhile; try again');
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.handled;
    final k = e.logicalKey;
    if (k == LogicalKeyboardKey.escape) {
      widget.onClose();
    } else if (k == LogicalKeyboardKey.enter || k == LogicalKeyboardKey.numpadEnter) {
      _move();
    } else if (k == LogicalKeyboardKey.keyP && _to != null) {
      setState(() => _picker = _whereSpec());
    } else if (k == LogicalKeyboardKey.keyM && _target != null) {
      setState(() => _picker = _milestoneSpec());
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    Widget chip(String key, String label, PickerSpec Function() spec, {bool enabled = true}) => GestureDetector(
      key: ValueKey('move-$key'),
      onTap: enabled ? () => setState(() => _picker = spec()) : null,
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
    final to = _to;
    final where = to == null ? 'nowhere yet' : moveDestinationLabel(_ws, to);
    final parent = _parent == null ? null : _ws.issue(_parent!);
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
            focusNode: _focus,
            onKeyEvent: _onKey,
            child: Container(
              key: const ValueKey('move'),
              width: 560,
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
                  TText('Move ${_i.id} ${_i.title}', kind: TextKind.heading, maxLines: 2),
                  const SizedBox(height: ThemeTokens.s2),
                  TText(
                    to == null
                        ? 'There is nowhere else for it yet: make a pod, and it can move there.'
                        : moveEffect(_ws, _i, to),
                    key: const ValueKey('move-effect'),
                    kind: TextKind.dim,
                    maxLines: 4,
                  ),
                  const SizedBox(height: ThemeTokens.s4),
                  Wrap(
                    spacing: ThemeTokens.s2,
                    runSpacing: ThemeTokens.s2,
                    children: [
                      chip('where', 'To: $where', _whereSpec, enabled: to != null),
                      chip(
                        'milestone',
                        _target == null
                            ? 'No milestone outside a project'
                            : (_target!.milestones[_milestone]?.title ?? 'No milestone'),
                        _milestoneSpec,
                        enabled: _target != null,
                      ),
                      chip(
                        'parent',
                        parent == null ? 'No parent' : '${parent.id} ${parent.title}',
                        _parentSpec,
                        enabled: _epics.isNotEmpty,
                      ),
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
                        'Move',
                        kind: ButtonKind.primary,
                        shortcut: '↵',
                        onPressed: _busy || to == null ? null : _move,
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

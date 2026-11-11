import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../state/controller.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import 'picker.dart';

/// Moves an issue to another project of its team, or to the team's Triage (PRD FI-4): destination, then the
/// milestone and parent epic there. The ID stays; links are rewritten by core. Enter moves, Esc closes.
class MoveDialog extends StatefulWidget {
  /// Creates the dialog for [issue].
  const MoveDialog({super.key, required this.controller, required this.issue, required this.onClose});

  /// App state.
  final WorkspaceController controller;

  /// The issue to move.
  final String issue;

  /// Closes it.
  final VoidCallback onClose;

  @override
  State<MoveDialog> createState() => _MoveDialogState();
}

class _MoveDialogState extends State<MoveDialog> {
  final _focus = FocusNode(debugLabel: 'move');
  String? _project, _milestone, _parent, _error;
  PickerSpec? _picker;
  var _busy = false;

  Workspace get _ws => widget.controller.workspace!;
  Issue get _i => _ws.issue(widget.issue)!;
  Project? get _target => _project == null ? null : _ws.project(_project!);

  @override
  void initState() {
    super.initState();
    // Default: the first other project of the team (or Triage), keeping the milestone if it exists there.
    final others = _ws.projects.values.where((p) => p.teamKey == _i.teamKey && p.id != _i.projectId).toList();
    _project = others.firstOrNull?.id;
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

  PickerSpec _whereSpec() => PickerSpec(
    title: 'Move ${widget.issue} to',
    items: () => [
      for (final p in _ws.projects.values.where((p) => p.teamKey == _i.teamKey && p.id != _i.projectId))
        PickerItem('p:${p.id}', '${p.id} ${p.title}', checked: _project == p.id),
      if (!_i.inTriage)
        PickerItem('triage', '${_ws.team(_i.teamKey)?.name ?? _i.teamKey} · Triage', checked: _project == null),
    ],
    choose: (it) => setState(() {
      _project = it.id == 'triage' ? null : it.id.substring(2);
      _keepMilestone();
    }),
  );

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
      for (final e in _ws.issues.values.where((e) => e.projectId == _project && e.type == IssueType.epic))
        PickerItem(e.id, '${e.id} ${e.title}', leading: StatusIcon(e.status), checked: _parent == e.id),
    ],
    choose: (it) => setState(() => _parent = it.id == 'none' ? null : it.id),
  );

  Future<void> _move() async {
    if (_busy) return;
    if (_project == null && _i.inTriage) {
      setState(() => _error = 'Pick a project');
      return;
    }
    setState(() => _busy = true);
    final r = await widget.controller.apply(
      MoveIssue(widget.issue, toProject: _project, milestone: _milestone, parent: _parent),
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
    } else if (k == LogicalKeyboardKey.keyP) {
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
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3, vertical: TickityThemeTokens.s2),
        decoration: BoxDecoration(
          color: t.raised,
          border: Border.all(color: t.border),
          borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
        ),
        child: TText(label, color: enabled ? null : t.textFaint),
      ),
    );
    final team = _ws.team(_i.teamKey);
    final where = _target != null ? '${_target!.id} ${_target!.title}' : '${team?.name ?? _i.teamKey} · Triage';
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
              padding: const EdgeInsets.all(TickityThemeTokens.s5),
              decoration: BoxDecoration(
                color: t.surface,
                border: Border.all(color: t.border),
                borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 8))],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TText('Move ${_i.id} ${_i.title}', kind: TextKind.heading, maxLines: 2),
                  const SizedBox(height: TickityThemeTokens.s2),
                  const TText('The ID stays; every link to it is rewritten.', kind: TextKind.dim),
                  const SizedBox(height: TickityThemeTokens.s4),
                  Wrap(
                    spacing: TickityThemeTokens.s2,
                    runSpacing: TickityThemeTokens.s2,
                    children: [
                      chip('where', 'To: $where', _whereSpec),
                      chip(
                        'milestone',
                        _target == null
                            ? 'No milestone in Triage'
                            : (_target!.milestones[_milestone]?.title ?? 'No milestone'),
                        _milestoneSpec,
                        enabled: _target != null,
                      ),
                      chip(
                        'parent',
                        parent == null ? 'No parent' : '${parent.id} ${parent.title}',
                        _parentSpec,
                        enabled: _target != null,
                      ),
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
                      TButton('Move', kind: ButtonKind.primary, shortcut: '↵', onPressed: _busy ? null : _move),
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

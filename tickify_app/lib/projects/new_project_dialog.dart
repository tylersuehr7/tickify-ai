import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/edit_results.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// New project: a title, in a team, with a status.
class NewProjectDialog extends StatefulWidget {
  /// Creates the dialog; [team] is the team it starts in.
  const NewProjectDialog({super.key, required this.repository, required this.nav, required this.onClose, this.team});

  /// The workspace.
  final WorkspaceRepository repository;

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

  Workspace get _ws => widget.repository.workspace!;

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
    final r = await widget.repository.apply(CreateProject(_team, title, status: _status));
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        final id = newIdFrom(r, RegExp(r'/(P-[A-Z]+-\d+) [^/]*/README\.md$'));
        widget.onClose();
        if (id.isNotEmpty) widget.nav.openProject(id);
        widget.repository.notice.value = Notice('Created $id $title');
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
          const SizedBox(height: ThemeTokens.s4),
          Wrap(
            spacing: ThemeTokens.s2,
            runSpacing: ThemeTokens.s2,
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
          const SizedBox(height: ThemeTokens.s4),
          Text(
            'Gets an overview document, a board, and a place for issues and resources.',
            style: TickifyTheme.of(context).small.copyWith(color: TickifyTheme.of(context).textFaint),
          ),
          DialogFooter(error: _error, label: 'Create project', busy: _busy, onClose: widget.onClose, onSubmit: _create),
        ],
      ),
    );
  }
}

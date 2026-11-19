import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/edit_results.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';

/// New milestone: a name and an optional target date, in one project. Its status is not chosen: it follows from
/// its issues.
class NewMilestoneDialog extends StatefulWidget {
  /// Creates the dialog for [project].
  const NewMilestoneDialog({
    super.key,
    required this.repository,
    required this.nav,
    required this.project,
    required this.onClose,
  });

  /// The workspace.
  final WorkspaceRepository repository;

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
  String? _error;
  var _busy = false;

  Workspace get _ws => widget.repository.workspace!;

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
    final r = await widget.repository.apply(
      CreateMilestone(widget.project, name, targetDate: date.isEmpty ? null : date),
    );
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        final id = newIdFrom(r, RegExp(r'/Milestones/P-[A-Z]+-\d+-(M\d+)\.md$'));
        widget.onClose();
        if (id.isNotEmpty) widget.nav.go(MilestoneTarget(widget.project, id));
        widget.repository.notice.value = Notice('Created $id $name');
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
      onClose: widget.onClose,
      onSubmit: _create,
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
          const SizedBox(height: ThemeTokens.s4),
          Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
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
          ),
          if (_dateProblem != null) ...[
            const SizedBox(height: ThemeTokens.s2),
            Text(_dateProblem!, style: TickifyTheme.of(context).small.copyWith(color: TickifyTheme.of(context).danger)),
          ],
          DialogFooter(
            error: _error,
            label: 'Create milestone',
            busy: _busy,
            onClose: widget.onClose,
            onSubmit: _create,
          ),
        ],
      ),
    );
  }
}

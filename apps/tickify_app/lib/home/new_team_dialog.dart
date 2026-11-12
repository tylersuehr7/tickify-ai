import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'team_rules.dart';

/// New team: a name, a key, and who is on it. The key is suggested from the name until you edit it.
class NewTeamDialog extends StatefulWidget {
  /// Creates the dialog.
  const NewTeamDialog({super.key, required this.repository, required this.nav, required this.onClose});

  /// The workspace.
  final WorkspaceRepository repository;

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

  Workspace get _ws => widget.repository.workspace!;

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
    final welcoming = widget.repository.workspace!.teams.isEmpty && widget.nav.current is WorkspaceTarget;
    final r = await widget.repository.apply(CreateTeam(key, name));
    if (!mounted) return;
    setState(() => _busy = false);
    switch (r) {
      case Applied():
        widget.onClose();
        if (!welcoming) widget.nav.go(TeamProjectsTarget(key));
        widget.repository.notice.value = Notice('Created team $name. Add its first project.');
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
          const SizedBox(height: ThemeTokens.s5),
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
          const SizedBox(height: ThemeTokens.s4),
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
          DialogFooter(error: _error, label: 'Create team', busy: _busy, onClose: widget.onClose, onSubmit: _create),
        ],
      ),
    );
  }
}

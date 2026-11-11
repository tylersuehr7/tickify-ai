import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import 'authoring_dialogs.dart';

/// "Make TickifyAI workspace": says exactly what it will write (type and format in `README.md`, created if there is
/// none; nothing else), takes a title, and then the folder is writable. The next step, making a team, follows.
class InitWorkspaceDialog extends StatefulWidget {
  /// Creates the dialog.
  const InitWorkspaceDialog({super.key, required this.controller, required this.onClose});

  /// App state.
  final WorkspaceController controller;

  /// Closes it; [done] when the folder is now a workspace.
  final void Function({bool done}) onClose;

  @override
  State<InitWorkspaceDialog> createState() => _InitWorkspaceDialogState();
}

class _InitWorkspaceDialogState extends State<InitWorkspaceDialog> {
  late final _title = TextEditingController(text: p.basename(widget.controller.root ?? 'Workspace'));
  final _focus = FocusNode(debugLabel: 'init-title');
  String? _error;
  var _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      _title.selection = TextSelection(baseOffset: 0, extentOffset: _title.text.length);
    });
  }

  @override
  void dispose() {
    _title.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _make() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'A workspace needs a title');
    if (_busy) return;
    setState(() => _busy = true);
    final r = await widget.controller.apply(InitWorkspace(title));
    if (!mounted) return;
    if (r is Applied) {
      await widget.controller.reload(); // read the folder again as a workspace
      if (!mounted) return;
      widget.onClose(done: true);
      widget.controller.notice.value = Notice('$title is a TickifyAI workspace. Make its first team.');
      return;
    }
    setState(() {
      _busy = false;
      _error = r is Rejected ? r.problem.message : 'The folder changed meanwhile; try again';
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final hasReadme = widget.controller.workspace?.notes.containsKey('README.md') ?? false;
    return DialogFrame(
      title: 'Make this folder a TickifyAI workspace',
      onClose: widget.onClose,
      onSubmit: _make,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            hasReadme
                ? 'TickifyAI will add two lines to the top of README.md (type: workspace and format: 1). Every '
                      'other file stays exactly as it is.'
                : 'TickifyAI will create README.md with type: workspace and format: 1. Every other file stays '
                      'exactly as it is.',
            style: t.dim,
          ),
          const SizedBox(height: TickityThemeTokens.s2),
          Text('Then you make a team: issues, projects and documents belong to one.', style: t.small),
          const SizedBox(height: TickityThemeTokens.s5),
          DialogField(
            label: 'Title',
            child: TInput(
              key: const ValueKey('init-title'),
              controller: _title,
              focusNode: _focus,
              onChanged: (_) => setState(() => _error = null),
              onSubmitted: (_) {
                _focus.requestFocus();
                _make();
              },
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: TickityThemeTokens.s3),
            TText(_error!, color: t.danger, maxLines: 3),
          ],
          const SizedBox(height: TickityThemeTokens.s5),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TButton('Cancel', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: widget.onClose),
              const SizedBox(width: TickityThemeTokens.s2),
              TButton('Make workspace', kind: ButtonKind.primary, shortcut: '↵', onPressed: _busy ? null : _make),
            ],
          ),
        ],
      ),
    );
  }
}

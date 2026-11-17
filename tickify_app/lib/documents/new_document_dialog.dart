import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'document_rules.dart';

/// New document: a title and where it lives (a library or a folder in one, or a project's documents).
class NewDocumentDialog extends StatefulWidget {
  /// Creates the dialog; [folder] is where it starts.
  const NewDocumentDialog({super.key, required this.repository, required this.nav, required this.onClose, this.folder});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (the new document opens afterwards).
  final Nav nav;

  /// Closes it.
  final VoidCallback onClose;

  /// The folder to start in: a library (the workspace's, a team's or a project's) or a folder in one.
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

  Workspace get _ws => widget.repository.workspace!;

  /// The document templates of the team the chosen folder belongs to.
  List<Note> get _templates {
    final team = _ws.teams.values.where((t) => _folder.startsWith('${t.folder}/')).firstOrNull;
    return team == null ? const [] : documentTemplates(_ws, team.key);
  }

  /// Every place a document can go: (folder, label). Each team's Library and its projects', with their folders; then
  /// the workspace's Library and its folders.
  List<(String, String)> get _places {
    Iterable<(String, String)> library(String root, String label) sync* {
      yield (root, label);
      for (final f in _libraryFolders(libraryTree(_ws, root: root))) {
        yield (f, '$label › ${f.substring(root.length + 1).replaceAll('/', ' › ')}');
      }
    }

    return [
      for (final t in _ws.teams.values) ...[
        ...library(teamLibrary(t), '${t.name} · Library'),
        for (final p in _ws.projects.values.where((p) => p.teamKey == t.key))
          ...library(projectLibrary(p), '${p.id} ${p.title} · Library'),
      ],
      ...library(libraryFolder, 'Library'),
    ];
  }

  static Iterable<String> _libraryFolders(LibraryEntry folder) sync* {
    for (final e in folder.children.where((e) => e.folder)) {
      yield e.path;
      yield* _libraryFolders(e);
    }
  }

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
    final r = await widget.repository.apply(CreateDocument(_folder, title, template: _template));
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
          const SizedBox(height: ThemeTokens.s4),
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
          const SizedBox(height: ThemeTokens.s2),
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
          DialogFooter(
            error: _error,
            label: 'Create document',
            busy: _busy,
            onClose: widget.onClose,
            onSubmit: _create,
          ),
        ],
      ),
    );
  }
}

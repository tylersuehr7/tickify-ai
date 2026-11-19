// The issue page's body: criteria, prose sections you edit in place, the Activity log, the title editor.
part of 'issue_page.dart';

/// The Log as Activity (UX-5): date, author (an agent badge for agents), session, text.
class _Activity extends StatelessWidget {
  const _Activity({required this.ws, required this.issue, this.onLink, this.linkable, this.onLog});
  final Workspace ws;
  final Issue issue;
  final ValueChanged<String>? onLog;
  final ValueChanged<String>? onLink;
  final bool Function(String target)? linkable;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final pod = ws.pod(issue.podKey);
    final log = issue.note.log;
    return Column(
      key: const ValueKey('activity'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const TText('Activity', kind: TextKind.heading),
        const SizedBox(height: ThemeTokens.s3),
        if (log.isEmpty) const TText('No Log lines yet', kind: TextKind.dim),
        for (final e in log)
          Padding(
            padding: const EdgeInsets.only(bottom: ThemeTokens.s4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: ThemeTokens.s3,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TText(e.date, kind: TextKind.small),
                    _author(t, pod, e.author),
                    if (e.session != null) TChip('session ${e.session}'),
                  ],
                ),
                const SizedBox(height: ThemeTokens.s2),
                MarkdownInline(e.text, onLink: onLink, linkable: linkable),
              ],
            ),
          ),
        if (onLog != null)
          _SubmitField(key: const ValueKey('log-composer'), placeholder: 'Add to the Log…', onSubmit: onLog!),
      ],
    );
  }

  Widget _author(ThemeTokens t, Pod? pod, String? author) {
    final who = author ?? pod?.lead ?? 'lead';
    final agent = author == 'agent' || (pod?.agents.contains(author) ?? false);
    return TChip(agent ? '⚙ $who' : who, color: agent ? t.info : null);
  }
}

/// A criteria section (PRD ED-3, ED-9): a click toggles a criterion (that line only); the field appends one.
class _Criteria extends StatelessWidget {
  const _Criteria({required this.repository, required this.issue, required this.section, required this.addField});
  final WorkspaceRepository repository;
  final Issue issue;
  final String section;
  final bool addField;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final crit = [
      for (final (k, c) in issue.note.criteria.indexed)
        if (c.section == section) (k, c),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (k, c) in crit)
          GestureDetector(
            key: ValueKey('criterion-$k'),
            behavior: HitTestBehavior.opaque,
            onTap: () => repository.apply(ToggleCriterion(issue.id, k, !c.checked)),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: Padding(
                padding: const EdgeInsets.only(bottom: ThemeTokens.s2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(top: 2, right: ThemeTokens.s3),
                      child: TaskCheckBox(checked: c.checked),
                    ),
                    Expanded(
                      child: MarkdownInline(
                        c.text.replaceAll(RegExp(r'\n\s*'), ' '),
                        style: c.checked ? t.body.copyWith(color: t.textDim) : t.body,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        if (addField)
          Padding(
            padding: const EdgeInsets.only(top: ThemeTokens.s2, bottom: ThemeTokens.s3),
            child: _SubmitField(
              key: const ValueKey('add-criterion'),
              placeholder: 'Add a criterion…',
              onSubmit: (text) => repository.apply(AddCriterion(issue.id, text)),
            ),
          ),
      ],
    );
  }
}

/// A one-line field that submits on Enter, clears, and keeps focus (the Log composer, add criterion).
class _SubmitField extends StatefulWidget {
  const _SubmitField({super.key, required this.placeholder, required this.onSubmit});
  final String placeholder;
  final ValueChanged<String> onSubmit;

  @override
  State<_SubmitField> createState() => _SubmitFieldState();
}

class _SubmitFieldState extends State<_SubmitField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TInput(
    controller: _text,
    focusNode: _focus,
    placeholder: widget.placeholder,
    onSubmitted: (v) {
      if (v.trim().isNotEmpty) widget.onSubmit(v.trim());
      _text.clear();
      _focus.requestFocus();
    },
  );
}

/// The title as an inline field (ED-2): Enter saves (a rename, FI-4), Esc or leaving the field cancels.
class _TitleEditor extends StatefulWidget {
  const _TitleEditor({super.key, required this.title, required this.onDone});
  final String title;
  final ValueChanged<String?> onDone;

  @override
  State<_TitleEditor> createState() => _TitleEditorState();
}

class _TitleEditorState extends State<_TitleEditor> {
  late final _text = TextEditingController(text: widget.title);
  final _focus = FocusNode(debugLabel: 'title');
  var _done = false;

  @override
  void initState() {
    super.initState();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: widget.title.length);
    _focus.addListener(() {
      if (!_focus.hasFocus) _finish(null);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _finish(String? title) {
    if (_done) return;
    _done = true;
    widget.onDone(title);
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    onKeyEvent: (node, e) {
      if (e is KeyDownEvent && e.logicalKey == LogicalKeyboardKey.escape) {
        _finish(null);
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: TInput(controller: _text, focusNode: _focus, onSubmitted: _finish),
  );
}

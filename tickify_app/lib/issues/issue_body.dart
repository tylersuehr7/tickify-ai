// The issue page's body: criteria, Add section, the Activity log, the title editor.
part of 'issue_page.dart';

/// The Log as Activity (UX-5): when (the date, with the time when the line has one), who (Human, or an agent's
/// badge), session, text.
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
                    TText(dateTimeText(e.date, time: e.time) ?? e.date, kind: TextKind.small),
                    _author(t, logAuthor(ws, e)),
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

  /// A person is "Human", whoever it was; an agent has its name and a mark.
  Widget _author(ThemeTokens t, String who) => who == waitingOnHuman ? TChip(who) : TChip('⚙ $who', color: t.info);
}

/// "Add section": a quiet button under an issue's sections, with a menu of the optional ones it does not have yet.
class _AddSection extends StatefulWidget {
  const _AddSection({required this.sections, required this.onAdd});
  final List<String> sections;
  final ValueChanged<String> onAdd;

  @override
  State<_AddSection> createState() => _AddSectionState();
}

class _AddSectionState extends State<_AddSection> with RowMenuHost {
  @override
  Widget build(BuildContext context) => withRowMenu(
    id: 'add-section-menu',
    width: 400,
    child: Padding(
      padding: const EdgeInsets.only(top: ThemeTokens.s3, bottom: ThemeTokens.s2),
      child: Align(
        alignment: Alignment.centerLeft,
        // The label lines up with the text above; the hover wash reaches past it.
        child: Transform.translate(
          offset: const Offset(-ThemeTokens.s4, 0),
          child: Builder(
            builder: (context) => TButton(
              '+ Add section',
              key: const ValueKey('add-section'),
              kind: ButtonKind.ghost,
              onPressed: () => showRowMenu(rowMenuUnder(context), [
                for (final s in widget.sections)
                  MenuItem('add-section-$s', s, closingRowMenu(() => widget.onAdd(s)), detail: sectionHints[s]),
              ]),
            ),
          ),
        ),
      ),
    ),
  );
}

/// A criteria section (PRD ED-3, ED-9): a click toggles a criterion (that line only); the field appends one.
class _Criteria extends StatelessWidget {
  const _Criteria({
    required this.repository,
    required this.issue,
    required this.section,
    required this.addField,
    this.adding = false,
    this.onSettled,
  });
  final WorkspaceRepository repository;
  final Issue issue;
  final String section;
  final bool addField;

  /// The section was just added and the file does not have it yet: the field has the cursor, and the section goes
  /// again ([onSettled]) when the field is left empty.
  final bool adding;
  final VoidCallback? onSettled;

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
              autofocus: adding,
              onLeftEmpty: adding ? onSettled : null,
              onSubmit: (text) async {
                await repository.apply(AddCriterion(issue.id, text));
                if (adding) onSettled?.call();
              },
            ),
          ),
      ],
    );
  }
}

/// A one-line field that submits on Enter, clears, and keeps focus (the Log composer, add criterion).
class _SubmitField extends StatefulWidget {
  const _SubmitField({
    super.key,
    required this.placeholder,
    required this.onSubmit,
    this.autofocus = false,
    this.onLeftEmpty,
  });
  final String placeholder;
  final ValueChanged<String> onSubmit;

  /// Takes the cursor when shown.
  final bool autofocus;

  /// The field lost the cursor with nothing typed.
  final VoidCallback? onLeftEmpty;

  @override
  State<_SubmitField> createState() => _SubmitFieldState();
}

class _SubmitFieldState extends State<_SubmitField> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _text.text.trim().isEmpty) widget.onLeftEmpty?.call();
    });
    if (widget.autofocus) {
      // The shell holds focus; take it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    }
  }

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

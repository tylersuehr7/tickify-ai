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
    final team = ws.team(issue.teamKey);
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
                    _author(t, team, e.author),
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

  Widget _author(ThemeTokens t, Team? team, String? author) {
    final who = author ?? team?.lead ?? 'lead';
    final agent = author == 'agent' || (team?.agents.contains(author) ?? false);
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

/// A prose section of an issue (Why, Scope, Out of scope…): rendered, and on click its Markdown to edit in place.
/// ⌘↵ or leaving the field saves (only that section is written, [SetSection]); Esc puts it back.
class _ProseSection extends StatefulWidget {
  const _ProseSection({
    super.key,
    required this.repository,
    required this.issue,
    required this.heading,
    required this.text,
    required this.writable,
    required this.render,
  });
  final WorkspaceRepository repository;
  final String issue, heading, text;
  final bool writable;
  final Widget Function(String markdown) render;

  @override
  State<_ProseSection> createState() => _ProseSectionState();
}

class _ProseSectionState extends State<_ProseSection> {
  final _text = TextEditingController();
  late final _focus = FocusNode(debugLabel: 'section-${widget.heading}', onKeyEvent: _onKey);
  var _editing = false, _hover = false;

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (!_focus.hasFocus && _editing) _finish(save: true);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _start() {
    _text.text = widget.text.trim();
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    setState(() => _editing = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _finish({required bool save}) {
    if (!_editing) return;
    setState(() => _editing = false);
    final next = _text.text.trim();
    if (save && next != widget.text.trim()) {
      widget.repository.apply(SetSection(widget.issue, widget.heading, next));
    }
    // Back to the shell's keys (J/K, Esc).
    if (_focus.hasFocus) Focus.maybeOf(context, createDependency: false)?.requestFocus();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent e) {
    if (e is! KeyDownEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.escape) {
      _finish(save: false);
      return KeyEventResult.handled;
    }
    if (e.logicalKey == LogicalKeyboardKey.enter && HardwareKeyboard.instance.isMetaPressed) {
      _finish(save: true);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final empty = widget.text.trim().isEmpty;
    final Widget content;
    if (_editing) {
      content = Container(
        key: ValueKey('section-editor-${widget.heading}'),
        padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s2),
        decoration: BoxDecoration(
          color: t.raised,
          border: Border.all(color: t.accent),
          borderRadius: BorderRadius.circular(ThemeTokens.radius),
          boxShadow: [BoxShadow(color: t.accent.withValues(alpha: .18), spreadRadius: 3)],
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TEditable(
              controller: _text,
              focusNode: _focus,
              style: ProseTheme.of(context).bodyStyle(t),
              maxLines: null,
              minLines: 3,
            ),
            const SizedBox(height: ThemeTokens.s2),
            Text('Markdown · ⌘↵ or click away to save · esc to cancel', style: t.small.copyWith(color: t.textFaint)),
          ],
        ),
      );
    } else if (empty) {
      content = Padding(
        padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
        child: Text(
          widget.writable ? 'Add ${widget.heading.toLowerCase()}…' : 'Nothing yet',
          style: t.body.copyWith(color: t.textFaint),
        ),
      );
    } else {
      content = widget.render(widget.text);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        widget.render('## ${widget.heading}'),
        if (_editing || !widget.writable)
          content
        else
          MouseRegion(
            cursor: SystemMouseCursors.text,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              key: ValueKey('section-edit-${widget.heading}'),
              behavior: HitTestBehavior.opaque,
              onTap: _start,
              child: AnimatedContainer(
                duration: ThemeTokens.quick,
                // The hover wash reaches a little past the text, so the text itself does not move.
                transform: Matrix4.translationValues(-ThemeTokens.s2, 0, 0),
                padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2),
                decoration: BoxDecoration(
                  color: _hover ? t.hover : null,
                  borderRadius: BorderRadius.circular(ThemeTokens.radius),
                ),
                child: content,
              ),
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

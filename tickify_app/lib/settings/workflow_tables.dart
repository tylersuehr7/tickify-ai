// The Workflow section's tables: statuses, labels and templates, one row each with its actions.
part of 'settings_page.dart';

/// A card holding rows (statuses, labels, templates): the canvas colour, a hairline, rounded.
class _Table extends StatelessWidget {
  const _Table({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: t.bg,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
      ),
      child: Column(children: children),
    );
  }
}

/// A table row: [leading] and [title] at the left, then a count and the actions, each in a fixed-width column whose
/// content starts at its left edge. The actions show on hover.
class _Row extends StatefulWidget {
  const _Row({
    super.key,
    required this.leading,
    required this.title,
    this.count,
    this.actions = const [],
    this.last = false,
    this.alwaysShowActions = false,
    this.actionsWidth = _actionsWidth,
  });

  /// The actions column's width (the same down a table, so they line up).
  final double actionsWidth;
  final Widget leading;
  final Widget title;
  final String? count;
  final List<Widget> actions;
  final bool last, alwaysShowActions;

  @override
  State<_Row> createState() => _RowState();
}

class _RowState extends State<_Row> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
        decoration: BoxDecoration(
          color: _hover ? t.hover : const Color(0x00000000),
          border: widget.last ? null : Border(bottom: BorderSide(color: t.border)),
        ),
        child: Row(
          children: [
            widget.leading,
            const SizedBox(width: ThemeTokens.s4),
            Expanded(child: widget.title),
            // At the right edge: the actions (on hover), then the count; both right-aligned in columns of the same
            // width on every row, so they line up down the table.
            SizedBox(
              width: widget.actionsWidth,
              child: Opacity(
                opacity: _hover || widget.alwaysShowActions ? 1 : 0,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: widget.actions),
              ),
            ),
            if (widget.count != null) ...[
              const SizedBox(width: ThemeTokens.s4),
              SizedBox(
                width: _countWidth,
                child: Text(
                  widget.count!,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: t.small.copyWith(color: t.textFaint),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A team's statuses, for its issues (`statuses`), projects (`project_statuses`), milestones (`milestone_statuses`)
/// or documents (`document_statuses`): add, move, rename, remove. Issues' six built-in statuses can be moved but not
/// renamed or removed. Document statuses can be made final (read-only), all but the first, where documents start.
class _Statuses extends StatelessWidget {
  const _Statuses({required this.vm, required this.team, required this.writable, required this.kind});
  final SettingsViewModel vm;
  final Team team;
  final bool writable;
  final StatusKind kind;

  @override
  Widget build(BuildContext context) {
    final ws = vm.repository.workspace!;
    final commands = ShellCommands.of(context);
    final statuses = statusesOf(team, kind);
    final uses = statusUseCounts(ws, team, kind);
    // Each list's own key prefixes, for rows and buttons: status-Todo and up-Todo, pstatus-Live and up-p-Live.
    final (row, a) = switch (kind) {
      StatusKind.issue => ('status', ''),
      StatusKind.project => ('pstatus', 'p-'),
      StatusKind.milestone => ('mstatus', 'm-'),
      StatusKind.document => ('dstatus', 'd-'),
    };
    final locked = kind == StatusKind.issue;
    final documents = kind == StatusKind.document;
    return _Table(
      children: [
        for (final (k, s) in statuses.indexed)
          _Row(
            key: ValueKey('$row-$s'),
            leading: StatusIcon(switch (kind) {
              StatusKind.issue => s,
              StatusKind.project => statusGlyphFor(s),
              StatusKind.milestone => milestoneGlyphFor(s),
              StatusKind.document => documentGlyphFor(s),
            }),
            title: Row(
              children: [
                Flexible(child: TText(s)),
                if (locked && builtinStatuses.contains(s)) ...[
                  const SizedBox(width: ThemeTokens.s3),
                  const TChip('Built in'),
                ],
                if (documents && team.documentFinalStatuses.contains(s)) ...[
                  const SizedBox(width: ThemeTokens.s3),
                  TChip('Final', key: ValueKey('final-chip-$s')),
                ],
              ],
            ),
            actionsWidth: documents ? _actionsWidth + 84 : _actionsWidth,
            count: (uses[s] ?? 0) == 0 ? 'unused' : '${uses[s]} ${kind.noun}${uses[s] == 1 ? '' : 's'}',
            last: !writable && k == statuses.length - 1,
            actions: !writable
                ? const []
                : [
                    if (documents)
                      _IconText(
                        team.documentFinalStatuses.contains(s) ? 'Not final' : 'Make final',
                        key: ValueKey('final-$a$s'),
                        // The first is where documents start, so never final.
                        onTap: k == 0 ? null : () => vm.setFinal(s, !team.documentFinalStatuses.contains(s)),
                      ),
                    _IconText('↑', key: ValueKey('up-$a$s'), onTap: k == 0 ? null : () => vm.moveStatus(kind, s, -1)),
                    _IconText(
                      '↓',
                      key: ValueKey('down-$a$s'),
                      onTap: k == statuses.length - 1 ? null : () => vm.moveStatus(kind, s, 1),
                    ),
                    if (locked && builtinStatuses.contains(s))
                      // Built in: no Rename or Remove, but their room is kept so the arrows line up with other rows.
                      for (final label in const ['Rename', 'Remove'])
                        IgnorePointer(child: Opacity(opacity: 0, child: _IconText(label)))
                    else ...[
                      _IconText(
                        'Rename',
                        key: ValueKey('rename-$a$s'),
                        onTap: () => commands?.pick(
                          nameSpec(
                            title: 'Rename status "$s"',
                            current: s,
                            apply: (n) => vm.renameStatus(kind, s, n.trim()),
                          ),
                        ),
                      ),
                      _IconText(
                        'Remove',
                        key: ValueKey('remove-$a$s'),
                        danger: true,
                        onTap: () => vm.removeStatus(kind, s), // refused, with the count, while in use
                      ),
                    ],
                  ],
          ),
        if (writable)
          _AddRow(
            key: ValueKey(switch (kind) {
              StatusKind.issue => 'add-status',
              StatusKind.project => 'add-project-status',
              StatusKind.milestone => 'add-milestone-status',
              StatusKind.document => 'add-document-status',
            }),
            placeholder: 'Add a status (it goes before the closing ones)',
            onAdd: (v) => vm.addStatus(kind, v),
          ),
      ],
    );
  }
}

/// A small text action (↑, Rename…), dimmed when it does nothing.
class _IconText extends StatelessWidget {
  const _IconText(this.label, {super.key, this.onTap, this.danger = false});
  final String label;
  final VoidCallback? onTap;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2 + 1, vertical: ThemeTokens.s2),
          child: Text(
            label,
            style: t.small.copyWith(
              color: onTap == null ? t.textFaint.withValues(alpha: .4) : (danger ? t.danger : t.textDim),
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

/// The last row of a table: a field that adds a value on Enter.
class _AddRow extends StatefulWidget {
  const _AddRow({super.key, required this.placeholder, required this.onAdd});
  final String placeholder;
  final ValueChanged<String> onAdd;

  @override
  State<_AddRow> createState() => _AddRowState();
}

class _AddRowState extends State<_AddRow> {
  final _text = TextEditingController();
  final _focus = FocusNode(debugLabel: 'settings-add');

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    _focus.requestFocus();
    final v = _text.text.trim();
    if (v.isEmpty) return;
    widget.onAdd(v);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(ThemeTokens.s3),
      child: TInput(controller: _text, focusNode: _focus, placeholder: widget.placeholder, onSubmitted: (_) => _add()),
    );
  }
}

/// A team's labels, for its issues or its projects: add, rename, remove. Removing one that is in use asks first.
class _Labels extends StatelessWidget {
  const _Labels({required this.vm, required this.team, required this.writable, required this.forProjects});
  final SettingsViewModel vm;
  final Team team;
  final bool writable, forProjects;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = vm.repository.workspace!;
    final commands = ShellCommands.of(context);
    final labels = forProjects ? team.projectLabels : team.labels;
    final noun = forProjects ? 'project' : 'issue';
    int uses(String l) => labelUseCount(ws, team, l, forProjects: forProjects);
    final prefix = forProjects ? 'plabel' : 'label';
    return _Table(
      children: [
        if (labels.isEmpty)
          _LabelsEmpty(key: ValueKey('$prefix-empty'), forProjects: forProjects)
        else
          for (final (k, l) in labels.indexed)
            _Row(
              key: ValueKey('$prefix-$l'),
              leading: SizedBox.square(dimension: 14, child: CustomPaint(painter: _TagPainter(t.textFaint))),
              title: Align(alignment: Alignment.centerLeft, child: TChip(l)),
              count: uses(l) == 0 ? 'unused' : '${uses(l)} $noun${uses(l) == 1 ? '' : 's'}',
              last: !writable && k == labels.length - 1,
              actions: !writable
                  ? const []
                  : [
                      _IconText(
                        'Rename',
                        key: ValueKey('rename-$prefix-$l'),
                        onTap: () => commands?.pick(
                          nameSpec(
                            title: 'Rename label "$l"',
                            current: l,
                            apply: (n) => vm.renameLabel(l, n.trim(), forProjects: forProjects),
                          ),
                        ),
                      ),
                      _IconText(
                        'Remove',
                        key: ValueKey('remove-$prefix-$l'),
                        danger: true,
                        onTap: uses(l) == 0
                            ? () => vm.removeLabel(l, forProjects: forProjects)
                            : () => commands?.pick(
                                PickerSpec(
                                  title: 'Remove "$l"?',
                                  items: () => [
                                    PickerItem('remove', 'Remove it from ${uses(l)} $noun${uses(l) == 1 ? '' : 's'}'),
                                    const PickerItem('keep', 'Keep it'),
                                  ],
                                  choose: (it) {
                                    if (it.id == 'remove') vm.removeLabel(l, forProjects: forProjects);
                                  },
                                ),
                              ),
                      ),
                    ],
            ),
        if (writable)
          Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: _AddRow(
              key: ValueKey('add-${forProjects ? 'project-' : ''}label'),
              placeholder: forProjects ? 'Add a project label, e.g. platform' : 'Add a label, e.g. bug',
              onAdd: (v) => vm.addLabel(v, forProjects: forProjects),
            ),
          ),
      ],
    );
  }
}

/// No labels yet: three tags, fanned out, and a line on what labels are for.
class _LabelsEmpty extends StatelessWidget {
  const _LabelsEmpty({super.key, required this.forProjects});
  final bool forProjects;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s5),
      child: Column(
        children: [
          SizedBox(width: 120, height: 56, child: CustomPaint(painter: _TagsPainter(t))),
          const SizedBox(height: ThemeTokens.s3),
          Text('No ${forProjects ? 'project ' : ''}labels yet', style: t.heading.copyWith(fontSize: 13.5)),
          const SizedBox(height: ThemeTokens.s1),
          Text(
            forProjects
                ? 'Group projects by theme, like platform or growth.'
                : 'Sort issues by theme, like bug, design or docs.',
            style: t.small,
          ),
        ],
      ),
    );
  }
}

/// A tag: a rounded body with a pointed end and a hole.
Path _tag(Rect r) {
  final tip = r.height / 2;
  return Path()
    ..moveTo(r.left + tip, r.top)
    ..lineTo(r.right - 3, r.top)
    ..quadraticBezierTo(r.right, r.top, r.right, r.top + 3)
    ..lineTo(r.right, r.bottom - 3)
    ..quadraticBezierTo(r.right, r.bottom, r.right - 3, r.bottom)
    ..lineTo(r.left + tip, r.bottom)
    ..lineTo(r.left, r.center.dy)
    ..close();
}

class _TagPainter extends CustomPainter {
  _TagPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Rect.fromLTWH(1, size.height * .25, size.width - 2, size.height * .5);
    canvas.drawPath(
      _tag(r),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.3
        ..strokeJoin = StrokeJoin.round,
    );
    canvas.drawCircle(Offset(r.left + r.height * .55, r.center.dy), 1.3, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_TagPainter old) => old.color != color;
}

class _TagsPainter extends CustomPainter {
  _TagsPainter(this.t);
  final ThemeTokens t;

  @override
  void paint(Canvas canvas, Size size) {
    final c = size.center(Offset.zero);
    for (final (angle, dx, dy, color) in [
      (-.32, -26.0, 4.0, t.info),
      (.28, 26.0, 6.0, t.warning),
      (-.04, 0.0, -6.0, t.accent),
    ]) {
      canvas.save();
      canvas.translate(c.dx + dx, c.dy + dy);
      canvas.rotate(angle);
      final r = Rect.fromCenter(center: Offset.zero, width: 52, height: 22);
      canvas.drawPath(_tag(r), Paint()..color = color.withValues(alpha: .16));
      canvas.drawPath(
        _tag(r),
        Paint()
          ..color = color.withValues(alpha: .7)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawCircle(Offset(r.left + 10, 0), 2.2, Paint()..color = color);
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(r.left + 17, -2, 22, 4), const Radius.circular(2)),
        Paint()..color = color.withValues(alpha: .55),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_TagsPainter old) => old.t != t;
}

/// The team's templates: the project overview and issue templates (built in until customized), and its document
/// templates.
class _Templates extends StatelessWidget {
  const _Templates({required this.vm, required this.team, required this.writable});
  final SettingsViewModel vm;
  final Team team;
  final bool writable;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = vm.repository.workspace!;
    final nav = vm.nav;
    final commands = ShellCommands.of(context);
    Widget title(String name, String detail) => Row(
      children: [
        Flexible(child: TText(name)),
        const SizedBox(width: ThemeTokens.s3),
        Flexible(
          child: Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.small.copyWith(color: t.textFaint),
          ),
        ),
      ],
    );

    /// A team-wide template (project overview, issue): customize it (from the built-in), edit it, or go back.
    Widget builtIn({required String kind, required String name, required String path, required String fallback}) {
      final custom = ws.notes.containsKey(path);
      return _Row(
        key: ValueKey('template-$kind'),
        leading: DocGlyph(color: t.textFaint),
        title: title(name, custom ? 'Customized · ${path.substring(team.folder.length + 1)}' : fallback),
        alwaysShowActions: true,
        actions: [
          if (writable || custom)
            _IconText(
              custom ? 'Edit' : 'Customize',
              key: ValueKey('template-$kind-edit'),
              onTap: custom ? () => nav.go(DocTarget(path)) : () => vm.customizeTemplate(kind, path),
            ),
          if (writable && custom)
            _IconText(
              'Reset',
              key: ValueKey('template-$kind-reset'),
              danger: true,
              onTap: () => vm.deleteTemplate(path),
            ),
        ],
      );
    }

    return _Table(
      children: [
        builtIn(
          kind: 'project',
          name: 'Project overview',
          path: projectTemplatePath(team),
          fallback: 'The built-in requirements outline',
        ),
        builtIn(
          kind: 'issue',
          name: 'Issue',
          path: '${team.folder}/Templates/Issue.md',
          fallback: 'The built-in issue: Why, criteria, Log',
        ),
        for (final n in documentTemplates(ws, team.key))
          _Row(
            key: ValueKey('template-${n.path}'),
            leading: DocGlyph(color: t.textFaint),
            title: title(p.basenameWithoutExtension(n.path), 'Document'),
            alwaysShowActions: true,
            actions: [
              _IconText('Edit', key: ValueKey('template-edit-${n.path}'), onTap: () => nav.go(DocTarget(n.path))),
              if (writable) ...[
                _IconText(
                  'Rename',
                  key: ValueKey('template-rename-${n.path}'),
                  onTap: () => commands?.pick(
                    nameSpec(
                      title: 'Rename template',
                      current: p.basenameWithoutExtension(n.path),
                      apply: (name) => vm.renameTemplate(n.path, name),
                    ),
                  ),
                ),
                _IconText(
                  'Delete',
                  key: ValueKey('template-delete-${n.path}'),
                  danger: true,
                  onTap: () => vm.deleteTemplate(n.path),
                ),
              ],
            ],
          ),
        if (writable)
          _AddRow(
            key: const ValueKey('add-template'),
            placeholder: 'New document template, e.g. Design review',
            onAdd: vm.addDocumentTemplate,
          ),
      ],
    );
  }
}

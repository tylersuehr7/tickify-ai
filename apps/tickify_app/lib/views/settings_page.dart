import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/settings.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../application/version.dart';
import '../state/actions.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'page_header.dart' show DocGlyph;
import 'picker.dart';
import 'shell_scope.dart';
import 'status_edit.dart';

/// Settings: **Appearance** (theme and accent, for this Mac), **Workflow** (each team's statuses and labels, kept in
/// its README), and **About** (version, build, the workspace).
class SettingsPage extends StatefulWidget {
  /// Creates the page.
  const SettingsPage({super.key, required this.controller, required this.nav});

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  String? _team;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final settings = AppSettingsScope.of(context);
    return ListenableBuilder(
      listenable: widget.controller,
      builder: (context, _) {
        final ws = widget.controller.workspace;
        // By name, as in the sidebar.
        final teams = (ws?.teams.values.toList() ?? <Team>[])..sort((a, b) => a.name.compareTo(b.name));
        final team = teams.where((x) => x.key == _team).firstOrNull ?? teams.firstOrNull;
        return ListView(
          key: const ValueKey('settings'),
          padding: const EdgeInsets.fromLTRB(
            TickityThemeTokens.s6 + 8,
            TickityThemeTokens.s6,
            TickityThemeTokens.s6 + 8,
            TickityThemeTokens.s6 * 2,
          ),
          children: [
            Align(
              alignment: Alignment.topLeft,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const TText('Settings', kind: TextKind.title),
                    const SizedBox(height: TickityThemeTokens.s2),
                    Text(
                      'Appearance is for this Mac. Workflow belongs to the workspace, in each team\'s README.',
                      style: t.dim,
                    ),
                    if (settings != null) ...[
                      const SizedBox(height: TickityThemeTokens.s6),
                      _Section(
                        title: 'Appearance',
                        children: [
                          _Field(
                            label: 'Theme',
                            child: _ThemeTiles(settings: settings),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Accent',
                            child: _Swatches(settings: settings),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Background',
                            hint: 'The window, canvas and panels are tinted from it, in light and dark.',
                            child: _Backgrounds(settings: settings),
                          ),
                        ],
                      ),
                    ],
                    if (ws != null && team != null) ...[
                      const SizedBox(height: TickityThemeTokens.s6),
                      _Section(
                        title: 'Workflow',
                        subtitle: ws.info.writable
                            ? null
                            : 'This folder is read-only, so its statuses and labels can be seen but not changed.',
                        trailing: teams.length > 1
                            ? TSegmented(
                                options: [for (final x in teams) x.name],
                                selected: teams.indexOf(team),
                                onSelect: (k) => setState(() => _team = teams[k].key),
                              )
                            : TText(team.name, kind: TextKind.dim),
                        children: [
                          _Field(
                            label: 'Statuses',
                            hint:
                                'The workflow, in order. The six built-in statuses carry TickifyAI\'s rules (claims, review, '
                                'agents), so they can be moved but not renamed or removed. Add your own around them.',
                            child: _Statuses(controller: widget.controller, team: team, writable: ws.info.writable),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Labels',
                            hint: 'Renaming or removing a label changes every issue that has it.',
                            child: _Labels(controller: widget.controller, team: team, writable: ws.info.writable),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Templates',
                            hint:
                                'Markdown files in the team\'s Templates folder. {{title}}, {{date}} and {{team}} (and {{id}} '
                                'for projects) are filled in; the first heading becomes the title.',
                            child: _Templates(
                              controller: widget.controller,
                              nav: widget.nav,
                              team: team,
                              writable: ws.info.writable,
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: TickityThemeTokens.s6),
                    _Section(
                      title: 'About',
                      children: [_About(controller: widget.controller)],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// A titled card.
class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.subtitle, this.trailing});
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      key: ValueKey('section-$title'),
      padding: const EdgeInsets.all(TickityThemeTokens.s5 + 4),
      decoration: BoxDecoration(
        color: t.raised,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg + 2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: t.heading.copyWith(fontSize: 15))),
              ?trailing,
            ],
          ),
          if (subtitle != null) ...[const SizedBox(height: TickityThemeTokens.s2), Text(subtitle!, style: t.small)],
          const SizedBox(height: TickityThemeTokens.s5),
          ...children,
        ],
      ),
    );
  }
}

/// A label above a control, with optional help.
class _Field extends StatelessWidget {
  const _Field({required this.label, required this.child, this.hint});
  final String label;
  final String? hint;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          label,
          style: t.small.copyWith(fontWeight: FontWeight.w600, color: t.textDim),
        ),
        if (hint != null) ...[
          const SizedBox(height: TickityThemeTokens.s1),
          Text(hint!, style: t.small.copyWith(color: t.textFaint)),
        ],
        const SizedBox(height: TickityThemeTokens.s3),
        child,
      ],
    );
  }
}

/// System / Light / Dark as little windows.
class _ThemeTiles extends StatelessWidget {
  const _ThemeTiles({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        for (final mode in AppearanceMode.values) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('theme-${mode.name}'),
              onTap: () => settings.mode = mode,
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: TickityThemeTokens.quick,
                    width: 136,
                    height: 88,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg),
                      border: Border.all(color: settings.mode == mode ? t.accent : t.border, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(TickityThemeTokens.radiusLg - 3),
                      child: CustomPaint(painter: _WindowPainter(mode, t.accent, settings.background.tint)),
                    ),
                  ),
                  const SizedBox(height: TickityThemeTokens.s2),
                  Text(
                    mode.label,
                    style: t.small.copyWith(
                      color: settings.mode == mode ? t.text : t.textDim,
                      fontWeight: settings.mode == mode ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: TickityThemeTokens.s4),
        ],
      ],
    );
  }
}

/// A miniature of the app: the frame, a few sidebar lines, the canvas. System is half light, half dark.
class _WindowPainter extends CustomPainter {
  _WindowPainter(this.mode, this.accent, this.tint);
  final AppearanceMode mode;
  final Color accent;
  final Color? tint;

  void _window(Canvas canvas, Size size, TickityThemeTokens k) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = k.chrome);
    final line = Paint()..color = k.textFaint.withValues(alpha: .5);
    for (var y = 0; y < 4; y++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(7, 14 + y * 9.0, y == 1 ? 16 : 22, 3.5), const Radius.circular(2)),
        y == 1 ? (Paint()..color = accent) : line,
      );
    }
    final canvasRect = Rect.fromLTWH(w * .3, 5, w * .7 - 5, h - 10);
    canvas.drawRRect(RRect.fromRectAndRadius(canvasRect, const Radius.circular(6)), Paint()..color = k.bg);
    final text = Paint()..color = k.textDim.withValues(alpha: .6);
    for (var y = 0; y < 3; y++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            canvasRect.left + 8,
            canvasRect.top + 10 + y * 10.0,
            canvasRect.width * (y == 0 ? .5 : .7),
            3.5,
          ),
          const Radius.circular(2),
        ),
        text,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    switch (mode) {
      case AppearanceMode.light:
        _window(canvas, size, TickityThemeTokens.light.withBackground(tint));
      case AppearanceMode.dark:
        _window(canvas, size, TickityThemeTokens.dark.withBackground(tint));
      case AppearanceMode.system:
        _window(canvas, size, TickityThemeTokens.light.withBackground(tint));
        canvas.save();
        canvas.clipPath(
          Path()
            ..moveTo(size.width * .62, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width, size.height)
            ..lineTo(size.width * .38, size.height)
            ..close(),
        );
        _window(canvas, size, TickityThemeTokens.dark.withBackground(tint));
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_WindowPainter old) => old.mode != mode || old.accent != accent || old.tint != tint;
}

/// The accent presets as round swatches; the chosen one is ringed and named.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        for (final a in accentPresets) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('accent-${a.id}'),
              onTap: () => settings.accent = a,
              child: AnimatedContainer(
                duration: TickityThemeTokens.quick,
                width: 30,
                height: 30,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: settings.accent.id == a.id ? a.on(t.brightness) : const Color(0x00000000),
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: a.on(t.brightness), shape: BoxShape.circle),
                ),
              ),
            ),
          ),
          const SizedBox(width: TickityThemeTokens.s2),
        ],
        const SizedBox(width: TickityThemeTokens.s3),
        Text(settings.accent.name, style: t.dim),
      ],
    );
  }
}

/// The background presets: each swatch is the window colour it gives, with its canvas inside.
class _Backgrounds extends StatelessWidget {
  const _Backgrounds({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final base = t.brightness == Brightness.dark ? TickityThemeTokens.dark : TickityThemeTokens.light;
    return Row(
      children: [
        for (final b in backgroundPresets) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('background-${b.id}'),
              onTap: () => settings.background = b,
              child: AnimatedContainer(
                duration: TickityThemeTokens.quick,
                width: 34,
                height: 34,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: settings.background.id == b.id ? t.accent : t.border, width: 2),
                ),
                child: ClipOval(child: CustomPaint(painter: _BackgroundSwatch(base.withBackground(b.tint)))),
              ),
            ),
          ),
          const SizedBox(width: TickityThemeTokens.s2),
        ],
        const SizedBox(width: TickityThemeTokens.s3),
        Text(settings.background.name, style: t.dim),
      ],
    );
  }
}

/// A swatch: the frame colour, with a corner of canvas.
class _BackgroundSwatch extends CustomPainter {
  _BackgroundSwatch(this.k);
  final TickityThemeTokens k;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = k.chrome);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(size.width * .42, size.height * .42, size.width, size.height),
        const Radius.circular(5),
      ),
      Paint()..color = k.bg,
    );
  }

  @override
  bool shouldRepaint(_BackgroundSwatch old) => old.k != k;
}

/// Where a new status goes: before Done (and Canceled), so it is part of the open workflow.
int insertAt(List<String> statuses) {
  final k = statuses.indexWhere((s) => s == 'Done' || s == 'Canceled');
  return k < 0 ? statuses.length : k;
}

class _Statuses extends StatelessWidget {
  const _Statuses({required this.controller, required this.team, required this.writable});
  final WorkspaceController controller;
  final Team team;
  final bool writable;

  void _set(List<String> values, {Map<String, String> renames = const {}}) =>
      controller.apply(SetTeamList(team.key, 'statuses', values, renames: renames));

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = controller.workspace!;
    final commands = ShellCommands.of(context);
    final statuses = team.statuses;
    final uses = <String, int>{};
    for (final i in ws.issues.values.where((i) => i.teamKey == team.key)) {
      uses[i.status] = (uses[i.status] ?? 0) + 1;
    }
    return Container(
      decoration: BoxDecoration(
        color: t.bg,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radius + 2),
      ),
      child: Column(
        children: [
          for (final (k, s) in statuses.indexed)
            _StatusRow(
              key: ValueKey('status-$s'),
              status: s,
              builtin: builtinStatuses.contains(s),
              uses: uses[s] ?? 0,
              writable: writable,
              first: k == 0,
              last: k == statuses.length - 1,
              onMove: (d) => _set(
                [...statuses]
                  ..removeAt(k)
                  ..insert(k + d, s),
              ),
              onRename: () => commands?.pick(
                nameSpec(
                  title: 'Rename status "$s"',
                  current: s,
                  apply: (n) => _set([...statuses]..[k] = n.trim(), renames: {s: n.trim()}),
                ),
              ),
              onRemove: () => _set([...statuses]..removeAt(k)),
            ),
          if (writable)
            _AddRow(
              key: const ValueKey('add-status'),
              placeholder: 'Add a status (it goes before Done)',
              onAdd: (v) => _set([...statuses]..insert(insertAt(statuses), v)),
            ),
        ],
      ),
    );
  }
}

class _StatusRow extends StatefulWidget {
  const _StatusRow({
    super.key,
    required this.status,
    required this.builtin,
    required this.uses,
    required this.writable,
    required this.first,
    required this.last,
    required this.onMove,
    required this.onRename,
    required this.onRemove,
  });
  final String status;
  final bool builtin, writable, first, last;
  final int uses;
  final ValueChanged<int> onMove;
  final VoidCallback onRename, onRemove;

  @override
  State<_StatusRow> createState() => _StatusRowState();
}

class _StatusRowState extends State<_StatusRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final w = widget;
    final custom = !w.builtin && w.writable;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
        decoration: BoxDecoration(
          color: _hover ? t.hover : const Color(0x00000000),
          border: w.last ? null : Border(bottom: BorderSide(color: t.border)),
        ),
        child: Row(
          children: [
            StatusIcon(w.status),
            const SizedBox(width: TickityThemeTokens.s4),
            Flexible(child: TText(w.status)),
            if (w.builtin) ...[const SizedBox(width: TickityThemeTokens.s3), const TChip('Built in')],
            const Spacer(),
            Text(
              w.uses == 0 ? 'unused' : '${w.uses} issue${w.uses == 1 ? '' : 's'}',
              style: t.small.copyWith(color: t.textFaint),
            ),
            if (w.writable) ...[
              const SizedBox(width: TickityThemeTokens.s3),
              Opacity(
                opacity: _hover ? 1 : 0,
                child: Row(
                  children: [
                    _IconText('↑', key: ValueKey('up-${w.status}'), onTap: w.first ? null : () => w.onMove(-1)),
                    _IconText('↓', key: ValueKey('down-${w.status}'), onTap: w.last ? null : () => w.onMove(1)),
                    if (custom) ...[
                      _IconText('Rename', key: ValueKey('rename-${w.status}'), onTap: w.onRename),
                      _IconText(
                        'Remove',
                        key: ValueKey('remove-${w.status}'),
                        danger: true,
                        onTap: w.onRemove, // refused, with the count, while issues use it
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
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
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s2 + 1, vertical: TickityThemeTokens.s2),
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

/// A row that adds a value on Enter.
class _AddRow extends StatefulWidget {
  const _AddRow({super.key, required this.placeholder, required this.onAdd, this.boxed = false});
  final String placeholder;
  final ValueChanged<String> onAdd;
  final bool boxed;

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
    final t = TickifyTheme.of(context);
    final field = TInput(
      controller: _text,
      focusNode: _focus,
      placeholder: widget.placeholder,
      onSubmitted: (_) => _add(),
    );
    if (widget.boxed) return SizedBox(width: 240, child: field);
    return Container(
      padding: const EdgeInsets.all(TickityThemeTokens.s3),
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: field,
    );
  }
}

class _Templates extends StatelessWidget {
  const _Templates({required this.controller, required this.nav, required this.team, required this.writable});
  final WorkspaceController controller;
  final Nav nav;
  final Team team;
  final bool writable;

  /// Applies [edit], then opens the template at [path] to write in.
  Future<void> _makeAndOpen(Edit edit, String path) async {
    if (await controller.apply(edit) is Applied) nav.go(DocTarget(path));
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = controller.workspace!;
    final commands = ShellCommands.of(context);
    final projectPath = projectTemplatePath(team);
    final custom = ws.notes.containsKey(projectPath);
    final docs = documentTemplates(ws, team.key);
    Widget row({required Key key, required String title, required String detail, required List<Widget> actions}) =>
        _HoverRow(
          key: key,
          child: Row(
            children: [
              DocGlyph(color: t.textFaint),
              const SizedBox(width: TickityThemeTokens.s4),
              Flexible(child: TText(title)),
              const SizedBox(width: TickityThemeTokens.s3),
              Text(detail, style: t.small.copyWith(color: t.textFaint)),
              const Spacer(),
              ...actions,
            ],
          ),
        );
    return Container(
      decoration: BoxDecoration(
        color: t.bg,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(TickityThemeTokens.radius + 2),
      ),
      child: Column(
        children: [
          row(
            key: const ValueKey('template-project'),
            title: 'Project overview',
            detail: custom ? 'Customized · Templates/Project.md' : 'The built-in requirements outline',
            actions: [
              if (writable)
                _IconText(
                  custom ? 'Edit' : 'Customize',
                  key: const ValueKey('template-project-edit'),
                  onTap: custom
                      ? () => nav.go(DocTarget(projectPath))
                      : () => _makeAndOpen(CreateTemplate(team.key, 'project'), projectPath),
                ),
              if (writable && custom)
                _IconText(
                  'Reset',
                  key: const ValueKey('template-project-reset'),
                  danger: true,
                  onTap: () => controller.apply(DeleteTemplate(projectPath)),
                ),
            ],
          ),
          for (final n in docs)
            row(
              key: ValueKey('template-${n.path}'),
              title: p.basenameWithoutExtension(n.path),
              detail: 'Document',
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
                        apply: (name) => controller.apply(RenameTemplate(n.path, name)),
                      ),
                    ),
                  ),
                  _IconText(
                    'Delete',
                    key: ValueKey('template-delete-${n.path}'),
                    danger: true,
                    onTap: () => controller.apply(DeleteTemplate(n.path)),
                  ),
                ],
              ],
            ),
          if (writable)
            _AddRow(
              key: const ValueKey('add-template'),
              placeholder: 'New document template, e.g. Design review',
              onAdd: (name) => _makeAndOpen(
                CreateTemplate(team.key, 'document', name: name),
                '${team.folder}/Templates/Documents/${sanitizeTitle(name)}.md',
              ),
            ),
        ],
      ),
    );
  }
}

/// A 40px row with a hover tint and a hairline under it.
class _HoverRow extends StatefulWidget {
  const _HoverRow({super.key, required this.child});
  final Widget child;

  @override
  State<_HoverRow> createState() => _HoverRowState();
}

class _HoverRowState extends State<_HoverRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: Container(
        height: 40,
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
        decoration: BoxDecoration(
          color: _hover ? t.hover : const Color(0x00000000),
          border: Border(bottom: BorderSide(color: t.border)),
        ),
        child: widget.child,
      ),
    );
  }
}

class _Labels extends StatelessWidget {
  const _Labels({required this.controller, required this.team, required this.writable});
  final WorkspaceController controller;
  final Team team;
  final bool writable;

  void _set(List<String> values, {Map<String, String> renames = const {}}) =>
      controller.apply(SetTeamList(team.key, 'labels', values, renames: renames));

  @override
  Widget build(BuildContext context) {
    final ws = controller.workspace!;
    final commands = ShellCommands.of(context);
    final labels = team.labels;
    int uses(String l) => ws.issues.values.where((i) => i.teamKey == team.key && i.labels.contains(l)).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (labels.isEmpty)
          const Padding(
            padding: EdgeInsets.only(bottom: TickityThemeTokens.s3),
            child: TText('No labels yet.', kind: TextKind.dim),
          )
        else
          Padding(
            padding: const EdgeInsets.only(bottom: TickityThemeTokens.s4),
            child: Wrap(
              spacing: TickityThemeTokens.s2,
              runSpacing: TickityThemeTokens.s2,
              children: [
                for (final (k, l) in labels.indexed)
                  _LabelChip(
                    key: ValueKey('label-$l'),
                    label: l,
                    uses: uses(l),
                    onTap: writable
                        ? () => commands?.pick(
                            PickerSpec(
                              title: 'Label "$l" · on ${uses(l)} issue${uses(l) == 1 ? '' : 's'}',
                              placeholder: 'Type a new name, or choose',
                              items: () => [
                                PickerItem(
                                  'remove',
                                  uses(l) == 0
                                      ? 'Remove the label'
                                      : 'Remove it (from ${uses(l)} issue${uses(l) == 1 ? '' : 's'})',
                                ),
                              ],
                              choose: (_) => _set([...labels]..removeAt(k)),
                              freeText: (n) {
                                _set([...labels]..[k] = n, renames: {l: n});
                                return null;
                              },
                            ),
                          )
                        : null,
                  ),
              ],
            ),
          ),
        if (writable)
          _AddRow(
            key: const ValueKey('add-label'),
            placeholder: 'Add a label',
            boxed: true,
            onAdd: (v) => _set([...labels, v]),
          ),
      ],
    );
  }
}

class _LabelChip extends StatefulWidget {
  const _LabelChip({super.key, required this.label, required this.uses, required this.onTap});
  final String label;
  final int uses;
  final VoidCallback? onTap;

  @override
  State<_LabelChip> createState() => _LabelChipState();
}

class _LabelChipState extends State<_LabelChip> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: widget.onTap == null ? SystemMouseCursors.basic : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4, vertical: TickityThemeTokens.s2 + 1),
          decoration: BoxDecoration(
            color: _hover && widget.onTap != null ? t.selected : t.hover,
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(widget.label, style: t.body.copyWith(fontWeight: FontWeight.w500)),
              const SizedBox(width: TickityThemeTokens.s3),
              Text('${widget.uses}', style: t.small.copyWith(color: t.textFaint)),
            ],
          ),
        ),
      ),
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.controller});
  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final v = appVersion();
    final ws = controller.workspace;
    Widget row(String label, String value, {bool mono = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 140, child: Text(label, style: t.dim)),
          Expanded(child: Text(value, style: mono ? t.mono : t.body)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [t.accent, Color.lerp(t.accent, const Color(0xFF000000), .35)!],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: const Text(
                '✓',
                style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: TickityThemeTokens.s4),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TickifyAI', style: t.heading.copyWith(fontSize: 16)),
                Text('An offline tracker whose database is your Markdown.', style: t.small),
              ],
            ),
          ],
        ),
        const SizedBox(height: TickityThemeTokens.s4),
        row('Version', v == null ? 'Development build' : v.version, mono: true),
        row('Build', v == null || v.build.isEmpty ? '—' : v.build, mono: true),
        row(
          'Workspace format',
          '$formatVersion${ws?.info.format == null ? '' : ' (this workspace: ${ws!.info.format})'}',
          mono: true,
        ),
        if (controller.root != null) row('Workspace', controller.root!, mono: true),
        const SizedBox(height: TickityThemeTokens.s3),
        Row(
          children: [
            TButton(
              'Install Command Line Tool',
              onPressed: () => controller.notice.value = Notice(describeInstall(installCli(bundled: bundledCli()))),
            ),
          ],
        ),
      ],
    );
  }
}

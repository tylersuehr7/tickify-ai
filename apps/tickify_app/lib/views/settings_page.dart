import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;
import 'package:tickify_core/tickify_core.dart';

import '../application/settings.dart';
import '../application/ui/flat_svg.dart';
import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../application/version.dart';
import '../state/actions.dart';
import '../state/controller.dart';
import '../state/nav.dart';
import 'page_header.dart' show DocGlyph;
import 'picker.dart';
import 'projects_page.dart' show statusGlyphFor, statusOf;
import 'shell_scope.dart';
import 'status_edit.dart';

/// Settings: **Appearance** (theme and accent, for this computer), **Workflow** (each team's statuses and labels, kept in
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
            // A column of cards, centred in a wide window.
            Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const TText('Settings', kind: TextKind.title),
                    const SizedBox(height: TickityThemeTokens.s2),
                    Text(
                      'Appearance is for this computer. Workflow belongs to the workspace, in each team\'s README.',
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
                            label: 'Issue Statuses',
                            hint:
                                'The issue workflow, in order. The built-in statuses carry TickifyAI\'s rules (triage, claims, '
                                'review, agents), so they can be moved but not renamed or removed. Add your own around them.',
                            child: _Statuses(
                              controller: widget.controller,
                              team: team,
                              writable: ws.info.writable,
                              kind: _StatusKind.issue,
                            ),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Issue Labels',
                            hint: 'Renaming or removing a label changes every issue that has it.',
                            child: _Labels(
                              controller: widget.controller,
                              team: team,
                              writable: ws.info.writable,
                              forProjects: false,
                            ),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Project Statuses',
                            hint:
                                'The project workflow, in order. Renaming one renames it on every project that has it.',
                            child: _Statuses(
                              controller: widget.controller,
                              team: team,
                              writable: ws.info.writable,
                              kind: _StatusKind.project,
                            ),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Project Labels',
                            hint: 'Labels for projects, apart from issue labels.',
                            child: _Labels(
                              controller: widget.controller,
                              team: team,
                              writable: ws.info.writable,
                              forProjects: true,
                            ),
                          ),
                          const SizedBox(height: TickityThemeTokens.s5),
                          _Field(
                            label: 'Milestone Statuses',
                            hint: 'The milestone workflow, in order. Renaming one renames it on every milestone that has it.',
                            child: _Statuses(
                              controller: widget.controller,
                              team: team,
                              writable: ws.info.writable,
                              kind: _StatusKind.milestone,
                            ),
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
                    const SizedBox(height: TickityThemeTokens.s6 * 2),
                    const _MadeBy(),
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
                child: ClipOval(
                  child: CustomPaint(
                    painter: _BackgroundSwatch(
                      TickityThemeTokens.light.withBackground(b.tint),
                      TickityThemeTokens.dark.withBackground(b.tint),
                    ),
                  ),
                ),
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

/// A swatch: the light frame over the dark one, split on the diagonal, so the tint reads in either appearance.
class _BackgroundSwatch extends CustomPainter {
  _BackgroundSwatch(this.light, this.dark);
  final TickityThemeTokens light, dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = dark.chrome);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = light.chrome,
    );
  }

  @override
  bool shouldRepaint(_BackgroundSwatch old) => old.light != light || old.dark != dark;
}

/// Where a new status goes: before the closing ones (Done, Canceled; Completed, Live), so it is part of the open
/// workflow.
int insertAt(List<String> statuses) {
  final k = statuses.indexWhere((s) => const {'Done', 'Canceled', 'Completed', 'Live'}.contains(s));
  return k < 0 ? statuses.length : k;
}

/// The widths of a table's trailing columns, the same on every row so they line up.
const _countWidth = 96.0, _actionsWidth = 210.0;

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
        borderRadius: BorderRadius.circular(TickityThemeTokens.radius + 2),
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
  });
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
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s4),
        decoration: BoxDecoration(
          color: _hover ? t.hover : const Color(0x00000000),
          border: widget.last ? null : Border(bottom: BorderSide(color: t.border)),
        ),
        child: Row(
          children: [
            widget.leading,
            const SizedBox(width: TickityThemeTokens.s4),
            Expanded(child: widget.title),
            // At the right edge: the actions (on hover), then the count; both right-aligned in columns of the same
            // width on every row, so they line up down the table.
            SizedBox(
              width: _actionsWidth,
              child: Opacity(
                opacity: _hover || widget.alwaysShowActions ? 1 : 0,
                child: Row(mainAxisAlignment: MainAxisAlignment.end, children: widget.actions),
              ),
            ),
            if (widget.count != null) ...[
              const SizedBox(width: TickityThemeTokens.s4),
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

/// Whose statuses a [_Statuses] table holds.
enum _StatusKind {
  issue('statuses', 'issue', 'status', ''),
  project('project_statuses', 'project', 'pstatus', 'p-'),
  milestone('milestone_statuses', 'milestone', 'mstatus', 'm-');

  const _StatusKind(this.key, this.noun, this.rowPrefix, this.actionPrefix);

  /// The team README key.
  final String key;

  /// What has them: issue, project, milestone.
  final String noun;

  /// Row keys: `status-Todo`, `pstatus-Live`, `mstatus-Planned`.
  final String rowPrefix;

  /// Action keys: `up-Todo`, `up-p-Live`, `up-m-Planned`.
  final String actionPrefix;
}

/// A team's statuses, for its issues (`statuses`), projects (`project_statuses`) or milestones
/// (`milestone_statuses`): add, move, rename, remove. Issues' six built-in statuses can be moved but not renamed or
/// removed.
class _Statuses extends StatelessWidget {
  const _Statuses({required this.controller, required this.team, required this.writable, required this.kind});
  final WorkspaceController controller;
  final Team team;
  final bool writable;
  final _StatusKind kind;

  void _set(List<String> values, {Map<String, String> renames = const {}}) =>
      controller.apply(SetTeamList(team.key, kind.key, values, renames: renames));

  @override
  Widget build(BuildContext context) {
    final ws = controller.workspace!;
    final commands = ShellCommands.of(context);
    final statuses = switch (kind) {
      _StatusKind.issue => team.statuses,
      _StatusKind.project => team.projectStatuses,
      _StatusKind.milestone => team.milestoneStatuses,
    };
    final projects = ws.projects.values.where((p) => p.teamKey == team.key);
    final used = switch (kind) {
      _StatusKind.issue => [for (final i in ws.issues.values.where((i) => i.teamKey == team.key)) i.status],
      _StatusKind.project => [for (final p in projects) statusOf(p)],
      _StatusKind.milestone => [
        for (final p in projects)
          for (final m in p.milestones.values) ?m.status,
      ],
    };
    final uses = <String, int>{};
    for (final s in used) {
      uses[s] = (uses[s] ?? 0) + 1;
    }
    final a = kind.actionPrefix;
    final locked = kind == _StatusKind.issue;
    return _Table(
      children: [
        for (final (k, s) in statuses.indexed)
          _Row(
            key: ValueKey('${kind.rowPrefix}-$s'),
            leading: StatusIcon(switch (kind) {
              _StatusKind.issue => s,
              _StatusKind.project => statusGlyphFor(s),
              _StatusKind.milestone => milestoneGlyphFor(s),
            }),
            title: Row(
              children: [
                Flexible(child: TText(s)),
                if (locked && builtinStatuses.contains(s)) ...[
                  const SizedBox(width: TickityThemeTokens.s3),
                  const TChip('Built in'),
                ],
              ],
            ),
            count: (uses[s] ?? 0) == 0 ? 'unused' : '${uses[s]} ${kind.noun}${uses[s] == 1 ? '' : 's'}',
            last: !writable && k == statuses.length - 1,
            actions: !writable
                ? const []
                : [
                    _IconText(
                      '↑',
                      key: ValueKey('up-$a$s'),
                      onTap: k == 0
                          ? null
                          : () => _set(
                              [...statuses]
                                ..removeAt(k)
                                ..insert(k - 1, s),
                            ),
                    ),
                    _IconText(
                      '↓',
                      key: ValueKey('down-$a$s'),
                      onTap: k == statuses.length - 1
                          ? null
                          : () => _set(
                              [...statuses]
                                ..removeAt(k)
                                ..insert(k + 1, s),
                            ),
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
                            apply: (n) => _set([...statuses]..[k] = n.trim(), renames: {s: n.trim()}),
                          ),
                        ),
                      ),
                      _IconText(
                        'Remove',
                        key: ValueKey('remove-$a$s'),
                        danger: true,
                        onTap: () => _set([...statuses]..removeAt(k)), // refused, with the count, while in use
                      ),
                    ],
                  ],
          ),
        if (writable)
          _AddRow(
            key: ValueKey(switch (kind) {
              _StatusKind.issue => 'add-status',
              _StatusKind.project => 'add-project-status',
              _StatusKind.milestone => 'add-milestone-status',
            }),
            placeholder: 'Add a status (it goes before the closing ones)',
            onAdd: (v) => _set([...statuses]..insert(insertAt(statuses), v)),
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
      padding: const EdgeInsets.all(TickityThemeTokens.s3),
      child: TInput(controller: _text, focusNode: _focus, placeholder: widget.placeholder, onSubmitted: (_) => _add()),
    );
  }
}

/// A team's labels, for its issues (`labels`) or its projects (`project_labels`), as a table: rename, remove (from
/// what has it, after asking), and add in the last row. With none yet, a small illustration says what they are for.
class _Labels extends StatelessWidget {
  const _Labels({required this.controller, required this.team, required this.writable, required this.forProjects});
  final WorkspaceController controller;
  final Team team;
  final bool writable, forProjects;

  String get _key => forProjects ? 'project_labels' : 'labels';

  void _set(List<String> values, {Map<String, String> renames = const {}}) =>
      controller.apply(SetTeamList(team.key, _key, values, renames: renames));

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = controller.workspace!;
    final commands = ShellCommands.of(context);
    final labels = forProjects ? team.projectLabels : team.labels;
    final noun = forProjects ? 'project' : 'issue';
    int uses(String l) => forProjects
        ? ws.projects.values.where((p) => p.teamKey == team.key && p.labels.contains(l)).length
        : ws.issues.values.where((i) => i.teamKey == team.key && i.labels.contains(l)).length;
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
                            apply: (n) => _set([...labels]..[k] = n.trim(), renames: {l: n.trim()}),
                          ),
                        ),
                      ),
                      _IconText(
                        'Remove',
                        key: ValueKey('remove-$prefix-$l'),
                        danger: true,
                        onTap: uses(l) == 0
                            ? () => _set([...labels]..removeAt(k))
                            : () => commands?.pick(
                                PickerSpec(
                                  title: 'Remove "$l"?',
                                  items: () => [
                                    PickerItem('remove', 'Remove it from ${uses(l)} $noun${uses(l) == 1 ? '' : 's'}'),
                                    const PickerItem('keep', 'Keep it'),
                                  ],
                                  choose: (it) {
                                    if (it.id == 'remove') _set([...labels]..removeAt(k));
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
              onAdd: (v) => _set([...labels, v]),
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
      padding: const EdgeInsets.symmetric(vertical: TickityThemeTokens.s5),
      child: Column(
        children: [
          SizedBox(width: 120, height: 56, child: CustomPaint(painter: _TagsPainter(t))),
          const SizedBox(height: TickityThemeTokens.s3),
          Text('No ${forProjects ? 'project ' : ''}labels yet', style: t.heading.copyWith(fontSize: 13.5)),
          const SizedBox(height: TickityThemeTokens.s1),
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
  final TickityThemeTokens t;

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
    Widget title(String name, String detail) => Row(
      children: [
        Flexible(child: TText(name)),
        const SizedBox(width: TickityThemeTokens.s3),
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
              onTap: custom ? () => nav.go(DocTarget(path)) : () => _makeAndOpen(CreateTemplate(team.key, kind), path),
            ),
          if (writable && custom)
            _IconText(
              'Reset',
              key: ValueKey('template-$kind-reset'),
              danger: true,
              onTap: () => controller.apply(DeleteTemplate(path)),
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
    );
  }
}

class _About extends StatelessWidget {
  const _About({required this.controller});
  final WorkspaceController controller;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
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
        // From pubspec.yaml (bundled), so it is the same on every platform.
        _Version(row: row),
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

/// The version and build rows, filled in once the bundled pubspec.yaml is read.
class _Version extends StatefulWidget {
  const _Version({required this.row});
  final Widget Function(String label, String value, {bool mono}) row;

  @override
  State<_Version> createState() => _VersionState();
}

class _VersionState extends State<_Version> {
  var _v = appVersionNow;

  @override
  void initState() {
    super.initState();
    if (_v == null) {
      appVersion().then((v) {
        if (mounted && v != null) setState(() => _v = v);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [widget.row('Version', v == null ? '–' : '${v.version} (${v.build})', mono: true)],
    );
  }
}

/// The studio's mark at the foot of Settings: quiet, centred, in its own colour.
class _MadeBy extends StatelessWidget {
  const _MadeBy();

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('made-by'),
      children: [const Opacity(opacity: .92, child: FlatSvgImage('assets/suehr-studios-full-logo.svg', height: 36))],
    );
  }
}

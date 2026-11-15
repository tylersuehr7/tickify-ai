import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import 'nav.dart';
import 'navigation_rules.dart';

part 'sidebar_widgets.dart';

/// The sidebar: the workspace's name on top (it opens the workspace menu), the rows (with a keyboard highlight and the current target
/// marked), and "New team" and the shortcuts sheet at the bottom. It has no panel of its own: it sits straight on
/// the window frame, and the content canvas floats beside it.
class Sidebar extends StatelessWidget {
  /// Creates the sidebar.
  const Sidebar({
    super.key,
    required this.workspaceName,
    required this.entries,
    required this.current,
    required this.highlight,
    required this.onOpen,
    this.canBack = false,
    this.canForward = false,
    this.onBack,
    this.onForward,
    this.onNew,
    this.onNewTeam,
    this.onShortcuts,
    this.onWorkspaceMenu,
  });

  /// The open workspace's name.
  final String workspaceName;

  /// The rows.
  final List<SidebarEntry> entries;

  /// The open target.
  final NavTarget current;

  /// The keyboard-highlighted row.
  final int highlight;

  /// Opens a row's target.
  final ValueChanged<int> onOpen;

  /// Whether the back arrow does anything.
  final bool canBack;

  /// Whether the forward arrow does anything.
  final bool canForward;

  /// Goes back.
  final VoidCallback? onBack;

  /// Goes forward.
  final VoidCallback? onForward;

  /// Opens the New menu below [anchor] for [team]: a team's "+" is the only thing that opens it.
  final void Function(Rect anchor, {String? team})? onNew;

  /// Opens the new-team dialog.
  final VoidCallback? onNewTeam;

  /// Opens the shortcuts sheet.
  final VoidCallback? onShortcuts;

  /// Opens the workspace menu below [anchor] (the workspace's name).
  final void Function(Rect anchor)? onWorkspaceMenu;

  /// The workspace's rows, then "Teams" and each team: its header (click: open or fold), and while open its rows on a
  /// guide line, growing and shrinking as it opens and folds.
  List<Widget> _rows(BuildContext context) {
    Widget row(int k, {bool inTeam = false}) {
      final e = entries[k];
      return _SidebarRow(
        key: ValueKey('sidebar-$k'),
        entry: e,
        selected: e.target != null && e.target == current,
        highlighted: k == highlight,
        inTeam: inTeam,
        onTap: e.target == null ? null : () => onOpen(k),
      );
    }

    final out = <Widget>[];
    var k = 0;
    while (k < entries.length && entries[k].team == null) {
      out.add(row(k++));
    }
    if (k < entries.length) out.add(const _SectionLabel('Teams'));
    while (k < entries.length) {
      final header = k, team = entries[k].team;
      final rows = <Widget>[];
      for (k++; k < entries.length && !entries[k].header && entries[k].team == team; k++) {
        rows.add(row(k, inTeam: true));
      }
      final e = entries[header];
      out.add(
        _TeamGroup(
          key: ValueKey('team-$team'),
          header: _TeamHeader(
            key: ValueKey('sidebar-$header'),
            entry: e,
            highlighted: header == highlight,
            // Folded, it says when what is on screen is inside it.
            holdsCurrent: e.collapsed && _teamOfTarget(current) == team,
            onTap: () => onOpen(header),
            onNew: onNew == null ? null : (rect) => onNew!(rect, team: team),
          ),
          rows: rows,
        ),
      );
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 240,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The window buttons sit at the left of this strip; back and forward at the right.
          SizedBox(
            height: ThemeTokens.titlebar,
            child: Padding(
              padding: const EdgeInsets.only(right: ThemeTokens.s3),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  _ArrowButton(key: const ValueKey('nav-back'), left: true, onTap: canBack ? onBack : null),
                  const SizedBox(width: 2),
                  _ArrowButton(key: const ValueKey('nav-forward'), left: false, onTap: canForward ? onForward : null),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s2, ThemeTokens.s3, 0),
            child: _WorkspaceButton(
              key: const ValueKey('workspace-button'),
              name: workspaceName,
              onTap: onWorkspaceMenu,
            ),
          ),
          Expanded(
            child: ListView(
              key: const ValueKey('sidebar-list'),
              padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s3, ThemeTokens.s4),
              children: _rows(context),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s2, ThemeTokens.s3, ThemeTokens.s3),
            child: Row(
              children: [
                Expanded(
                  child: _Pill(
                    key: const ValueKey('sidebar-new-team'),
                    glyph: _Glyph.plus,
                    label: 'New team',
                    onTap: onNewTeam,
                    quiet: true,
                  ),
                ),
                const SizedBox(width: ThemeTokens.s2),
                MouseRegion(
                  cursor: SystemMouseCursors.click,
                  child: GestureDetector(
                    key: const ValueKey('sidebar-shortcuts'),
                    behavior: HitTestBehavior.opaque,
                    onTap: onShortcuts,
                    child: Padding(padding: const EdgeInsets.all(ThemeTokens.s2), child: const TKbd('?')),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// The team a sidebar target belongs to, if any.
String? _teamOfTarget(NavTarget at) => switch (at) {
  TriageTarget(:final team) || TeamIssuesTarget(:final team) || TeamProjectsTarget(:final team) => team,
  LibraryTarget(:final team) => team,
  _ => null,
};

import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import 'nav.dart';
import 'navigation_rules.dart';

part 'sidebar_tiles.dart';
part 'sidebar_widgets.dart';

/// The sidebar: the workspace's name on top (it opens the workspace menu), the workspace's views as a row of tiles,
/// the pods and their rows (with a keyboard highlight and the current target marked; "Pods" has + for a new pod), and
/// at the foot Settings, Problems and the shortcuts sheet. It has no panel of its own: it sits straight on the
/// window frame, and the content canvas floats beside it. The strip above it is the window's: its buttons, and the
/// shell's toolbar (the button that folds the sidebar away, Back, Forward, search).
class Sidebar extends StatelessWidget {
  /// Creates the sidebar.
  const Sidebar({
    super.key,
    required this.workspaceName,
    required this.entries,
    required this.current,
    required this.highlight,
    required this.onOpen,
    this.onNew,
    this.onNewPod,
    this.onShortcuts,
    this.onWorkspaceMenu,
    this.problems,
    this.onSettings,
    this.onProblems,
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

  /// Opens the New menu below [anchor] for [pod]: a pod's "+" is the only thing that opens it.
  final void Function(Rect anchor, {String? pod})? onNew;

  /// Opens the new-pod dialog.
  final VoidCallback? onNewPod;

  /// Opens the shortcuts sheet.
  final VoidCallback? onShortcuts;

  /// Opens the workspace menu below [anchor] (the workspace's name).
  final void Function(Rect anchor)? onWorkspaceMenu;

  /// How many problems lint found (null: not known yet).
  final int? problems;

  /// Opens Settings.
  final VoidCallback? onSettings;

  /// Opens Problems.
  final VoidCallback? onProblems;

  /// The workspace's views as tiles, then "Pods" and each pod: its header (click: open or fold), and while open its
  /// rows on a guide line, growing and shrinking as it opens and folds.
  List<Widget> _rows(BuildContext context) {
    Widget row(int k, {bool inPod = false}) {
      final e = entries[k];
      return _SidebarRow(
        key: ValueKey('sidebar-$k'),
        entry: e,
        selected: e.target != null && e.target == current,
        highlighted: k == highlight,
        inPod: inPod,
        onTap: e.target == null ? null : () => onOpen(k),
      );
    }

    final out = <Widget>[];
    var k = 0;
    final tiles = <Widget>[];
    for (; k < entries.length && entries[k].tile; k++) {
      final e = entries[k], at = k;
      tiles.add(
        _SidebarTile(
          key: ValueKey('sidebar-$k'),
          entry: e,
          selected: e.target == current,
          highlighted: k == highlight,
          onTap: () => onOpen(at),
        ),
      );
    }
    if (tiles.isNotEmpty) out.add(_TileRow(tiles: tiles));
    while (k < entries.length && entries[k].pod == null) {
      out.add(row(k++));
    }
    if (k < entries.length) {
      out.add(
        _SectionLabel(
          'Pods',
          action: onNewPod == null
              ? null
              : _LabelAction(key: const ValueKey('sidebar-new-pod'), label: 'New pod', onTap: onNewPod!),
        ),
      );
    }
    while (k < entries.length) {
      final header = k, pod = entries[k].pod;
      final rows = <Widget>[];
      for (k++; k < entries.length && !entries[k].header && entries[k].pod == pod; k++) {
        rows.add(row(k, inPod: true));
      }
      final e = entries[header];
      out.add(
        _PodGroup(
          key: ValueKey('pod-$pod'),
          header: _PodHeader(
            key: ValueKey('sidebar-$header'),
            entry: e,
            highlighted: header == highlight,
            // Folded, it says when what is on screen is inside it.
            holdsCurrent: e.collapsed && _podOfTarget(current) == pod,
            onTap: () => onOpen(header),
            onNew: onNew == null ? null : (rect) => onNew!(rect, pod: pod),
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
      width: ThemeTokens.sidebarWidth,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The window's buttons and the sidebar's toggle sit in this strip (the shell draws the toggle).
          const SizedBox(height: ThemeTokens.titlebar),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
            child: _WorkspaceButton(
              key: const ValueKey('workspace-button'),
              name: workspaceName,
              onTap: onWorkspaceMenu,
            ),
          ),
          Expanded(
            child: ListView(
              key: const ValueKey('sidebar-list'),
              padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s2, ThemeTokens.s3, ThemeTokens.s4),
              children: _rows(context),
            ),
          ),
          // The foot: Settings and Problems (which grows into a red pill when lint finds something), and the
          // shortcuts sheet.
          _Foot(
            current: current,
            problems: problems,
            onSettings: onSettings,
            onProblems: onProblems,
            onShortcuts: onShortcuts,
          ),
        ],
      ),
    );
  }
}

/// The pod a sidebar target belongs to, if any.
String? _podOfTarget(NavTarget at) => switch (at) {
  PodIssuesTarget(:final pod) || PodProjectsTarget(:final pod) => pod,
  LibraryTarget(:final pod) => pod,
  _ => null,
};

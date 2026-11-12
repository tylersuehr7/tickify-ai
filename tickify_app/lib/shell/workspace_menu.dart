import 'package:flutter/widgets.dart';
import 'package:path/path.dart' as p;

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/platform.dart';
import 'nav.dart';
import 'shell_view_model.dart';

/// The menu on the sidebar's workspace name, as in Linear: this workspace (its Settings, its folder), the recent
/// workspaces to switch to, opening or creating another, and closing this one.
class WorkspaceMenu extends StatelessWidget {
  /// Creates the menu below [anchor].
  const WorkspaceMenu({super.key, required this.vm, required this.anchor});

  /// The shell, which does what the menu offers.
  final ShellViewModel vm;

  /// The workspace name's rectangle, in window coordinates.
  final Rect anchor;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final root = vm.repository.root ?? '';
    final name = workspaceName(vm.repository.workspace?.info.title, root);
    final others = vm.otherWorkspaces;
    return PopoverMenu(
      id: 'workspace-menu',
      anchor: anchor,
      width: 280,
      onClose: vm.close,
      header: Padding(
        padding: const EdgeInsets.fromLTRB(ThemeTokens.s2, ThemeTokens.s2, ThemeTokens.s2, ThemeTokens.s3),
        child: Row(
          children: [
            WorkspaceMark(name, size: 30),
            const SizedBox(width: ThemeTokens.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.heading),
                  const SizedBox(height: 2),
                  Text(
                    friendlyPath(root),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(color: t.textFaint),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      entries: [
        const MenuDivider(),
        MenuItem('workspace-settings', 'Settings', () {
          vm.close();
          vm.nav.go(const SettingsTarget());
        }, shortcut: '⌘,'),
        MenuItem('workspace-folder', 'Show in its folder', () {
          vm.close();
          showInFolder(root);
        }),
        if (others.isNotEmpty) ...[
          const MenuDivider(),
          const MenuLabel('Switch workspace'),
          for (final other in others)
            MenuItem(
              'switch-$other',
              p.basename(other),
              () => vm.switchWorkspace(other),
              leading: WorkspaceMark(p.basename(other), size: 18),
              detail: friendlyPath(p.dirname(other)),
            ),
        ],
        const MenuDivider(),
        MenuItem('workspace-open', 'Open workspace…', vm.pickAndOpenWorkspace),
        MenuItem('workspace-create', 'Create workspace…', vm.pickAndCreateWorkspace),
        const MenuDivider(),
        MenuItem('workspace-close', 'Close workspace', vm.closeWorkspace),
      ],
    );
  }
}

/// What a workspace is called: its title, else its folder's name.
String workspaceName(String? title, String root) => title ?? p.basename(root);

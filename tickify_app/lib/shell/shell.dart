import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../ai/prompt_dialog.dart';
import '../application/settings.dart';
import '../common/markdown/markdown_view.dart';
import '../common/picker.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/platform.dart';
import '../data/workspace_repository.dart';
import '../document_editor/export.dart';
import '../document_editor/history_dialog.dart';
import '../documents/compare_dialog.dart';
import '../documents/new_document_dialog.dart';
import '../home/new_pod_dialog.dart';
import '../issues/create_issue_dialog.dart';
import '../issues/move_issue_dialog.dart';
import '../mermaid_viewer/mermaid_diagram_viewer.dart';
import '../projects/new_milestone_dialog.dart';
import '../projects/new_project_dialog.dart';
import '../start/init_workspace_dialog.dart';
import '../start/start_view.dart';
import 'conflict_dialog.dart';
import 'nav.dart';
import 'navigation_rules.dart';
import 'new_menu.dart';
import 'palette.dart';
import 'shell_notices.dart';
import 'shell_scope.dart';
import 'shell_view_model.dart';
import 'shortcuts_dialog.dart';
import 'sidebar.dart';
import 'tab_strip.dart';
import 'view_path_bar.dart';
import 'window_toolbar.dart';
import 'workspace_menu.dart';

/// The app shell: the sidebar and the main area, with whatever is open over them (dialogs, menus, pickers, the
/// palette), the toast and the conflict dialog. Keys go to the [ShellViewModel]; this widget keeps the keyboard
/// focus where the next shortcut will land.
class Shell extends StatefulWidget {
  /// Creates the shell.
  const Shell({super.key, required this.repository, required this.nav, required this.main});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation and selection.
  final Nav nav;

  /// Builds the main area for a target.
  final Widget Function(BuildContext context, NavTarget target) main;

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  late var _vm = ShellViewModel(repository: widget.repository, nav: widget.nav);
  final _focus = FocusNode(debugLabel: 'shell');
  ShellOverlay? _wasOpen;

  @override
  void initState() {
    super.initState();
    _listen();
    FocusManager.instance.addListener(_focusDropped);
    _commands = windowCommands.listen((command) => _vm.onWindowCommand(command));
  }

  /// What the menu bar asks of this window (File › New Tab…).
  late final StreamSubscription<String> _commands;

  /// A widget that had the keyboard went away (a menu or field that closed), leaving it with the window itself:
  /// take it back, or the next shortcut would go nowhere.
  void _focusDropped() {
    final f = FocusManager.instance.primaryFocus;
    if (f == null || (f is FocusScopeNode && f.focusedChild == null)) _takeFocusSoon();
  }

  /// What the Library and the workspace's Issues show and whether the sidebar is folded are preferences. The
  /// session's memory is what the views read; whatever changes one says so there (`nav.memoryChanged`), and here
  /// it is kept for the next launch.
  void _keepPreferences() {
    final memory = widget.nav.memory;
    context.getInheritedWidgetOfExactType<AppSettingsScope>()?.notifier
      ?..libraryShowsPods = memory.libraryShowsPods
      ..libraryShowsProjects = memory.libraryShowsProjects
      ..issuesShowPods = memory.issuesShowPods
      ..issuesShowProjects = memory.issuesShowProjects
      ..sidebarCollapsed = memory.sidebarCollapsed;
  }

  void _listen() {
    _vm.addListener(_overlayChanged);
    widget.nav.addListener(_keepPreferences);
    widget.nav.addListener(_takeFocusSoon);
    widget.nav.selection.editingTitle.addListener(_titleEditChanged);
  }

  void _unlisten(Nav nav) {
    _vm.removeListener(_overlayChanged);
    nav.removeListener(_keepPreferences);
    nav.removeListener(_takeFocusSoon);
    nav.selection.editingTitle.removeListener(_titleEditChanged);
  }

  @override
  void didUpdateWidget(Shell old) {
    super.didUpdateWidget(old);
    if (old.repository != widget.repository || old.nav != widget.nav) {
      _unlisten(old.nav);
      _vm.dispose();
      _vm = ShellViewModel(repository: widget.repository, nav: widget.nav);
      _listen();
    }
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_focusDropped);
    unawaited(_commands.cancel());
    _unlisten(widget.nav);
    _vm.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// A dialog that closed took the keyboard with it: take it back.
  void _overlayChanged() {
    if (_wasOpen != null && _vm.overlay == null) _focus.requestFocus();
    _wasOpen = _vm.overlay;
  }

  /// The title field took focus with it when it closed: take it back.
  void _titleEditChanged() {
    if (widget.nav.selection.editingTitle.value == null) _takeFocusSoon();
  }

  /// A field that had focus (the Log composer, a filter) goes away with the old view: take focus back, or the
  /// next shortcut would go nowhere.
  void _takeFocusSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && !_focus.hasFocus) _focus.requestFocus();
  });

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) return KeyEventResult.ignored;
    final hw = HardwareKeyboard.instance;
    final typing = FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<EditableText>() != null;
    final result = _vm.onKey(event.logicalKey, meta: hw.isMetaPressed, shift: hw.isShiftPressed, typing: typing);
    // Esc in a text field hands the keyboard back to the shell.
    if (typing && event.logicalKey == LogicalKeyboardKey.escape && result == KeyEventResult.handled) {
      _focus.requestFocus();
    }
    return result;
  }

  /// Runs [action] after the palette's own close has settled (its item callbacks fire while it is closing).
  void _afterPalette(VoidCallback action) => WidgetsBinding.instance.addPostFrameCallback((_) => action());

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final repository = widget.repository, nav = widget.nav;
    return Listener(
      onPointerDown: (e) {
        // The mouse's back and forward buttons.
        if (e.buttons & kBackMouseButton != 0) nav.back();
        if (e.buttons & kForwardMouseButton != 0) nav.forward();
        // A ⌘-click opens where it goes in a new tab, behind this page (nothing under the pointer goes anywhere
        // before the button comes up, and this is told first).
        nav.opensInNewTab =
            e.buttons == kPrimaryMouseButton &&
            HardwareKeyboard.instance.isMetaPressed &&
            _vm.overlay == null &&
            repository.workspace != null;
      },
      // The click is over once what it tapped has heard of it (taps are told after this).
      onPointerUp: (_) => scheduleMicrotask(() => nav.opensInNewTab = false),
      onPointerCancel: (_) => nav.opensInNewTab = false,
      child: Focus(
        focusNode: _focus,
        autofocus: true,
        onKeyEvent: _onKey,
        child: ListenableBuilder(
          listenable: Listenable.merge([repository, nav, _vm]),
          builder: (context, _) => Stack(
            children: [
              Positioned.fill(
                child: ShellCommands(
                  newIssue: _vm.newIssue,
                  newProject: ({pod}) => _vm.startNew(NewKind.project, pod: pod),
                  newDocument: ({folder}) => _vm.startNew(NewKind.document, folder: folder),
                  newPod: () => _vm.startNew(NewKind.pod),
                  newMilestone: ({project}) => _vm.startNew(NewKind.milestone, project: project),
                  pick: (spec) => _vm.show(PickerOverlay(spec)),
                  initWorkspace: _vm.offerInit,
                  showPrompt: _vm.showPrompt,
                  editProperty: _vm.editProperty,
                  showHistory: _vm.showHistory,
                  compare: _vm.compare,
                  share: _vm.openShareMenu,
                  showMermaidDiagram: _vm.showMermaidDiagram,
                  child: _body(t),
                ),
              ),
              if (_vm.overlay case final overlay?) Positioned.fill(child: _overlay(overlay)),
              // Keyed: the layers above come and go (dialogs); unkeyed, the toast would be matched to another layer's
              // element when one closes in the same frame, and lose the notice it shows.
              Positioned(
                key: const ValueKey('toast-layer'),
                left: 0,
                right: 0,
                bottom: ThemeTokens.s6,
                child: NoticeToast(notice: repository.notice),
              ),
              Positioned.fill(
                key: const ValueKey('conflict-layer'),
                child: ValueListenableBuilder(
                  valueListenable: repository.conflict,
                  builder: (context, pending, _) => pending == null
                      ? const SizedBox.shrink()
                      : ConflictDialog(
                          key: ObjectKey(pending),
                          pending: pending,
                          onResolve: (mine) {
                            unawaited(repository.resolveConflict(keepMine: mine));
                            _focus.requestFocus();
                          },
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// The dialog, menu, picker or palette for [overlay].
  Widget _overlay(ShellOverlay overlay) {
    final repository = widget.repository, nav = widget.nav;
    return switch (overlay) {
      MoveIssueOverlay(:final issue) => MoveDialog(repository: repository, issue: issue, onClose: _vm.close),
      CreateIssueOverlay(:final pod) => CreateDialog(
        repository: repository,
        nav: nav,
        at: nav.current,
        pod: pod,
        onClose: _vm.close,
      ),
      NewThingOverlay(kind: NewKind.pod) => NewPodDialog(
        key: const ValueKey('new-pod'),
        repository: repository,
        nav: nav,
        onClose: _vm.close,
      ),
      NewThingOverlay(kind: NewKind.project, :final pod) => NewProjectDialog(
        key: const ValueKey('new-project'),
        repository: repository,
        nav: nav,
        pod: pod ?? _vm.currentPod,
        onClose: _vm.close,
      ),
      NewThingOverlay(kind: NewKind.document, :final folder) => NewDocumentDialog(
        key: const ValueKey('new-document'),
        repository: repository,
        nav: nav,
        folder: folder,
        onClose: _vm.close,
      ),
      NewThingOverlay(kind: NewKind.milestone, :final project) => NewMilestoneDialog(
        key: const ValueKey('new-milestone'),
        repository: repository,
        nav: nav,
        project: project!,
        onClose: _vm.close,
      ),
      NewThingOverlay() => const SizedBox.shrink(),
      PickerOverlay(:final spec) => Picker(key: ObjectKey(spec), spec: spec, refresh: repository, onClose: _vm.close),
      PromptOverlay(:final title, :final text) => PromptDialog(
        key: const ValueKey('prompt'),
        repository: repository,
        title: title,
        text: text,
        onClose: _vm.close,
      ),
      InitWorkspaceOverlay() => InitWorkspaceDialog(
        key: const ValueKey('init-workspace'),
        repository: repository,
        onClose: ({done = false}) => _vm.finishInit(done: done),
      ),
      WorkspaceMenuOverlay(:final anchor) => WorkspaceMenu(vm: _vm, anchor: anchor),
      HistoryOverlay(:final path) => HistoryDialog(repository: repository, path: path, onClose: _vm.close),
      CompareOverlay(:final older, :final newer) => CompareDialog(
        repository: repository,
        older: older,
        newer: newer,
        onClose: _vm.close,
      ),
      MermaidDiagramOverlay(:final code) => MermaidDiagramViewer(code: code, onClose: _vm.close),
      ShareMenuOverlay(:final anchor, :final path) => PopoverMenu(
        id: 'share-menu',
        anchor: anchor,
        width: 220,
        onClose: _vm.close,
        entries: [
          for (final format in ExportFormat.values.reversed)
            MenuItem('export-${format.extension}', 'Export as ${format.label}…', () => _vm.export(path, format)),
        ],
      ),
      ShortcutsOverlay() => ShortcutsDialog(key: const ValueKey('shortcuts'), onClose: _vm.close),
      NewMenuOverlay(:final anchor, :final pod) => NewMenu(
        anchor: anchor,
        podName: repository.workspace?.pod(pod)?.name,
        onClose: _vm.close,
        onPick: (kind) => _vm.startNew(kind, pod: pod, folder: _vm.podFolder(pod)),
      ),
      PaletteOverlay(:final mode, :final query) => Palette(
        key: ValueKey((mode, query)),
        mode: mode,
        initialQuery: query,
        results: mode == PaletteMode.search
            ? searchResults(repository, nav)
            : paletteCommands(
                repository,
                nav,
                openSearch: () => _afterPalette(() => _vm.openPalette(PaletteMode.search)),
                move: (id) => _afterPalette(() => _vm.editProperty(id, 'move')),
                create: (kind) => _afterPalette(() => _vm.startNew(kind)),
                prompt: (title, text) => _afterPalette(() => _vm.showPrompt(title, text)),
                shortcuts: () => _afterPalette(() => _vm.show(const ShortcutsOverlay())),
                switchWorkspace: (root) => _afterPalette(() => _vm.switchWorkspace(root)),
                openWorkspace: () => _afterPalette(_vm.pickAndOpenWorkspace),
                createWorkspace: () => _afterPalette(_vm.pickAndCreateWorkspace),
                closeWorkspace: () => _afterPalette(_vm.closeWorkspace),
                document: _vm.documentInView,
                showHistory: (path) => _afterPalette(() => _vm.showHistory(path)),
                export: (path, format) => _afterPalette(() => _vm.export(path, format)),
                newWindow: () => _afterPalette(_vm.newWindow),
                toggleSidebar: () => _afterPalette(_vm.toggleSidebar),
              ),
        onClose: _vm.close,
      ),
    };
  }

  /// The sidebar on the window frame, and the main view on a rounded canvas that floats beside it (Arc-style); the
  /// Start view, alone, until a workspace is open.
  Widget _body(ThemeTokens t) {
    // Opening a workspace from the Start view: the Start view zooms past and fades, the workspace settles in.
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 560),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, a) {
        final leavingStart = child.key == const ValueKey('start-layer');
        return FadeTransition(
          opacity: a,
          child: ScaleTransition(
            scale: Tween<double>(begin: leavingStart ? 1.06 : .97, end: 1).animate(a),
            child: child,
          ),
        );
      },
      child: _vm.atStart
          ? KeyedSubtree(
              key: const ValueKey('start-layer'),
              child: MainViewKeys(
                handler: _vm.mainKeys,
                child: StartView(
                  repository: widget.repository,
                  nav: widget.nav,
                  onInit: _vm.offerInit,
                  onCreated: () => _vm.startNew(NewKind.pod),
                ),
              ),
            )
          : KeyedSubtree(key: const ValueKey('shell-layer'), child: _workspaceBody(t)),
    );
  }

  /// The sidebar (unless it is folded away) and the canvas beside it. The toolbar sits over the top of the sidebar,
  /// beside the window's buttons, and stays there as the sidebar comes and goes: the canvas runs to the top of the
  /// window while the sidebar is shown, and starts below the toolbar while it is not.
  Widget _workspaceBody(ThemeTokens t) {
    final repository = widget.repository, nav = widget.nav;
    const inset = ThemeTokens.canvasInset;
    final radius = BorderRadius.circular(ThemeTokens.radiusCanvas);
    final collapsed = _vm.sidebarCollapsed;
    final body = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Folding slides the sidebar out to the left as the canvas takes its room.
        TweenAnimationBuilder<double>(
          tween: Tween(end: collapsed ? 0 : 1),
          duration: ThemeTokens.sidebarMotion,
          curve: Curves.easeOutCubic,
          builder: (context, shown, child) => shown == 0
              ? const SizedBox(width: inset)
              : ClipRect(
                  child: Align(
                    alignment: Alignment.centerRight,
                    widthFactor: (inset + shown * (ThemeTokens.sidebarWidth - inset)) / ThemeTokens.sidebarWidth,
                    child: Opacity(opacity: shown, child: child),
                  ),
                ),
          child: Sidebar(
            workspaceName: repository.workspaceName,
            onWorkspaceMenu: _vm.openWorkspaceMenu,
            entries: _vm.entries,
            current: sidebarSection(repository.workspace, nav.current),
            highlight: _vm.keyboardHighlight ? _vm.highlight : -1,
            onOpen: (k) => _vm.openEntry(k, byKeyboard: false),
            onNew: (anchor, {pod}) => pod == null ? null : _vm.openMenu(anchor, pod),
            onNewPod: () => _vm.startNew(NewKind.pod),
            onShortcuts: () => _vm.show(const ShortcutsOverlay()),
            problems: repository.problems?.length,
            onSettings: () => nav.go(const SettingsTarget()),
            onProblems: () => nav.go(const ProblemsTarget()),
          ),
        ),
        Expanded(
          child: AnimatedPadding(
            duration: ThemeTokens.sidebarMotion,
            curve: Curves.easeOutCubic,
            padding: EdgeInsets.only(top: collapsed ? ThemeTokens.titlebar : inset),
            child: _canvas(t, radius),
          ),
        ),
      ],
    );
    return Stack(
      children: [
        Positioned.fill(child: body),
        Positioned(
          left: ThemeTokens.windowButtons,
          top: (ThemeTokens.titlebar - WindowToolbar.button) / 2,
          child: WindowToolbar(
            sidebarCollapsed: collapsed,
            onToggleSidebar: _vm.toggleSidebar,
            canBack: nav.canGoBack,
            canForward: nav.canGoForward,
            onBack: nav.back,
            onForward: nav.forward,
            onSearch: () => _vm.openPalette(PaletteMode.commands),
          ),
        ),
      ],
    );
  }

  /// The page, on a rounded sheet that floats on the window's frame.
  Widget _canvas(ThemeTokens t, BorderRadius radius) {
    final repository = widget.repository, nav = widget.nav;
    const inset = ThemeTokens.canvasInset;
    return Padding(
      padding: const EdgeInsets.fromLTRB(0, 0, inset, inset),
      child: DecoratedBox(
        decoration: BoxDecoration(borderRadius: radius, boxShadow: ThemeTokens.canvasShadow),
        child: Container(
          key: const ValueKey('canvas'),
          clipBehavior: Clip.antiAlias,
          foregroundDecoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: t.border),
          ),
          decoration: BoxDecoration(color: t.bg, borderRadius: radius),
          child: repository.workspace == null
              ? Center(child: TText(repository.loading ? 'Loading…' : 'No workspace open', kind: TextKind.dim))
              : MainViewKeys(
                  handler: _vm.mainKeys,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (nav.tabs.length > 1)
                        TabStrip(
                          titles: [for (final at in nav.tabs) tabTitle(repository.workspace, at)],
                          ids: [for (var k = 0; k < nav.tabs.length; k++) nav.tabId(k)],
                          active: nav.activeTab,
                          onSelect: nav.selectTab,
                          onClose: nav.closeTab,
                          onNew: nav.newTab,
                        ),
                      if (repository.workspace!.info case WorkspaceInfo(writable: false, :final notWritableReason))
                        ReadOnlyBanner(
                          reason: repository.workspace!.info.canConvert
                              ? 'this workspace is in an older format: convert it to use it here'
                              : notWritableReason ?? 'this folder is not writable',
                          onInit: repository.workspace!.info.canInitialize ? _vm.offerInit : null,
                          onConvert: repository.workspace!.info.canConvert ? repository.convert : null,
                        ),
                      Expanded(
                        child: LinkTitles(
                          titleOf: (target) => linkTitle(repository.workspace!, target),
                          child: KeyedSubtree(
                            // A tab's page is its own, even when another tab shows the same one.
                            key: ValueKey((nav.activeTabId, nav.current)),
                            child: widget.main(context, nav.current),
                          ),
                        ),
                      ),
                      // Where the view is on disk. A project, an issue, a document and a milestone show
                      // their own (with what their pages add to it).
                      if (nav.current is! ProjectTarget)
                        if (viewPath(repository.workspace!, nav.current) case final path?)
                          ViewPathBar(repository: repository, nav: nav, path: path, view: viewStep(nav.current)),
                    ],
                  ),
                ),
        ),
      ),
    );
  }
}

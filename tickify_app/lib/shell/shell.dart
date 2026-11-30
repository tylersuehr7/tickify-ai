import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../ai/prompt_dialog.dart';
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
import 'shell_scope.dart';
import 'shell_view_model.dart';
import 'shortcuts_dialog.dart';
import 'sidebar.dart';
import 'tab_strip.dart';
import 'view_path_bar.dart';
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

  void _listen() {
    _vm.addListener(_overlayChanged);
    widget.nav.addListener(_takeFocusSoon);
    widget.nav.selection.editingTitle.addListener(_titleEditChanged);
  }

  void _unlisten(Nav nav) {
    _vm.removeListener(_overlayChanged);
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

  /// The sidebar and the canvas.
  Widget _workspaceBody(ThemeTokens t) {
    final repository = widget.repository, nav = widget.nav;
    const inset = ThemeTokens.canvasInset;
    final radius = BorderRadius.circular(ThemeTokens.radiusCanvas);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Sidebar(
          workspaceName: workspaceName(repository.workspace?.info.title, repository.root ?? ''),
          onWorkspaceMenu: _vm.openWorkspaceMenu,
          canBack: nav.canGoBack,
          canForward: nav.canGoForward,
          onBack: nav.back,
          onForward: nav.forward,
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
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(0, inset, inset, inset),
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
                            SearchBar(onTap: () => _vm.openPalette(PaletteMode.commands)),
                            if (repository.workspace!.info case WorkspaceInfo(
                              writable: false,
                              :final notWritableReason,
                            ))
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
          ),
        ),
      ],
    );
  }
}

/// The top of the canvas: one wide search field, above every page's title. It opens the command palette (⌘K):
/// search issues, projects and documents, go anywhere, make things.
class SearchBar extends StatefulWidget {
  /// Creates the bar.
  const SearchBar({super.key, required this.onTap});

  /// Opens the palette.
  final VoidCallback onTap;

  @override
  State<SearchBar> createState() => _SearchBarState();
}

class _SearchBarState extends State<SearchBar> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s4, ThemeTokens.s6, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            onEnter: (_) => setState(() => _hover = true),
            onExit: (_) => setState(() => _hover = false),
            child: GestureDetector(
              key: const ValueKey('search-bar'),
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: AnimatedContainer(
                duration: ThemeTokens.quick,
                height: 36,
                padding: const EdgeInsets.only(left: ThemeTokens.s4, right: ThemeTokens.s3),
                decoration: BoxDecoration(
                  color: _hover ? Color.alphaBlend(t.hover, t.raised) : t.raised,
                  border: Border.all(color: _hover ? t.accent.withValues(alpha: .45) : t.border),
                  borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
                ),
                child: Row(
                  children: [
                    SizedBox.square(dimension: 15, child: CustomPaint(painter: _SearchGlyph(t.textFaint))),
                    const SizedBox(width: ThemeTokens.s3),
                    Expanded(
                      child: Text(
                        'Search issues, projects and documents, or run a command',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body.copyWith(color: t.textFaint),
                      ),
                    ),
                    const TKbd('⌘K'),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchGlyph extends CustomPainter {
  _SearchGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(Offset(w * .44, w * .44), w * .3, p);
    canvas.drawLine(Offset(w * .67, w * .67), Offset(w - 1.5, w - 1.5), p);
  }

  @override
  bool shouldRepaint(_SearchGlyph old) => old.color != color;
}

/// The last [Notice], shown for a few seconds at the bottom of the window.
class NoticeToast extends StatefulWidget {
  /// Creates the toast.
  const NoticeToast({super.key, required this.notice});

  /// The notice to show.
  final ValueNotifier<Notice?> notice;

  @override
  State<NoticeToast> createState() => _NoticeToastState();
}

class _NoticeToastState extends State<NoticeToast> {
  Notice? _shown;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.notice.addListener(_changed);
  }

  @override
  void dispose() {
    widget.notice.removeListener(_changed);
    _hide?.cancel();
    super.dispose();
  }

  void _changed() {
    _hide?.cancel();
    setState(() => _shown = widget.notice.value);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final n = _shown;
    if (n == null) return const SizedBox.shrink();
    return Center(
      child: Container(
        key: const ValueKey('notice'),
        constraints: const BoxConstraints(maxWidth: 560),
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6 - 4, vertical: ThemeTokens.s3 + 1),
        decoration: BoxDecoration(
          color: t.surface,
          border: Border.all(color: n.error ? t.danger.withValues(alpha: .6) : t.border),
          borderRadius: BorderRadius.circular(99),
          boxShadow: ThemeTokens.popoverShadow,
        ),
        child: TText(n.text, color: n.error ? t.danger : null, maxLines: 2),
      ),
    );
  }
}

/// The read-only banner (PRD WS-6, WS-7): this folder isn't a workspace in this format, so TickifyAI won't write to it.
class ReadOnlyBanner extends StatelessWidget {
  /// Creates the banner.
  const ReadOnlyBanner({super.key, required this.reason, this.onInit, this.onConvert});

  /// Why (from `WorkspaceInfo.notWritableReason`).
  final String reason;

  /// Offers to make the folder a workspace, when it can be one.
  final VoidCallback? onInit;

  /// Converts a copy of an older-format workspace and opens it, when it is one.
  final VoidCallback? onConvert;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      key: const ValueKey('read-only'),
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s3),
      decoration: BoxDecoration(
        color: t.warning.withValues(alpha: .14),
        border: Border(bottom: BorderSide(color: t.warning.withValues(alpha: .5))),
      ),
      child: Row(
        children: [
          TText('Read-only', color: t.warning),
          const SizedBox(width: ThemeTokens.s4),
          Expanded(child: TText('$reason. TickifyAI will not write to this folder.', maxLines: null)),
          if (onInit != null) ...[
            const SizedBox(width: ThemeTokens.s4),
            TButton(
              'Make TickifyAI workspace…',
              key: const ValueKey('banner-init'),
              kind: ButtonKind.primary,
              onPressed: onInit,
            ),
          ],
          if (onConvert != null) ...[
            const SizedBox(width: ThemeTokens.s4),
            TButton(
              'Convert a copy',
              key: const ValueKey('banner-convert'),
              kind: ButtonKind.primary,
              onPressed: onConvert,
            ),
          ],
        ],
      ),
    );
  }
}

// The `/` command menu and the `[[` link menu, hanging from the caret of the block being edited.
part of 'document_editor.dart';

/// Shows the editor's open menu (if any) in the window's overlay, just below where the `/` or `[[` was typed.
class _CaretMenu extends StatefulWidget {
  const _CaretMenu({required this.vm, required this.caretKey, required this.child, this.below});
  final DocumentEditorViewModel vm;
  final GlobalKey<EditableTextState> caretKey;
  final Widget child;

  /// Shown under the block being edited (a diagram's live drawing).
  final Widget? below;

  @override
  State<_CaretMenu> createState() => _CaretMenuState();
}

class _CaretMenuState extends State<_CaretMenu> {
  final _portal = OverlayPortalController();

  /// Where the menu goes (window coordinates), measured after layout; null until then.
  Offset? _at;
  int? _measuredFor;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _portal.show();
    });
  }

  /// Measures where the menu's start is drawn, once per menu (the start does not move while the query is typed).
  void _measure(int start) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final editable = widget.caretKey.currentState?.renderEditable;
      if (editable == null || !editable.attached || !editable.hasSize) return;
      final offset = (start - 1).clamp(0, editable.plainText.length);
      final caret = editable.getLocalRectForCaret(TextPosition(offset: offset));
      final at = editable.localToGlobal(caret.bottomLeft);
      setState(() {
        _at = at;
        _measuredFor = start;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final menu = widget.vm.menu;
    if (menu != null && menu.start != _measuredFor) _measure(menu.start);
    return OverlayPortal(
      controller: _portal,
      overlayChildBuilder: (context) {
        final m = widget.vm.menu, at = _at;
        if (m == null || at == null || m.start != _measuredFor || widget.vm.menuLength == 0) {
          return const SizedBox.shrink();
        }
        final size = MediaQuery.sizeOf(context);
        const width = 340.0, height = 320.0;
        final below = at.dy + 6 + height < size.height;
        return Positioned(
          left: at.dx.clamp(8.0, size.width - width - 8),
          top: below ? at.dy + 6 : null,
          bottom: below ? null : size.height - at.dy + 28,
          width: width,
          child: _MenuList(vm: widget.vm, maxHeight: height),
        );
      },
      child: widget.below == null
          ? widget.child
          : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [widget.child, widget.below!]),
    );
  }
}

/// The rows of the open menu.
class _MenuList extends StatelessWidget {
  const _MenuList({required this.vm, required this.maxHeight});
  final DocumentEditorViewModel vm;
  final double maxHeight;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final slash = vm.menu is SlashMenu;
    final rows = <Widget>[
      if (slash)
        for (final (k, c) in vm.slashItems.indexed)
          _MenuRow(
            key: ValueKey('slash-${c.id}'),
            selected: k == vm.menuIndex,
            onTap: () => vm.chooseMenuItem(k),
            onHover: () => vm.highlightMenu(k),
            child: Row(
              children: [
                Expanded(child: Text(c.label, style: t.body)),
                if (c.hint.isNotEmpty) Text(c.hint, style: t.mono.copyWith(color: t.textFaint, fontSize: 11)),
              ],
            ),
          )
      else
        for (final (k, s) in vm.linkItems.indexed)
          _MenuRow(
            key: ValueKey('link-item-$k'),
            selected: k == vm.menuIndex,
            onTap: () => vm.chooseMenuItem(k),
            onHover: () => vm.highlightMenu(k),
            child: Row(
              children: [
                SizedBox(
                  width: 70,
                  child: Text(s.kind, style: t.small.copyWith(color: t.textFaint)),
                ),
                Flexible(
                  child: Text(s.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body),
                ),
                const SizedBox(width: ThemeTokens.s3),
                Expanded(
                  child: Text(
                    s.detail,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: t.small.copyWith(color: t.textFaint),
                  ),
                ),
              ],
            ),
          ),
    ];
    return Container(
      key: ValueKey(slash ? 'slash-menu' : 'link-menu'),
      constraints: BoxConstraints(maxHeight: maxHeight),
      padding: const EdgeInsets.all(ThemeTokens.s2),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border.all(color: t.border),
        borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
        boxShadow: ThemeTokens.popoverShadow,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(ThemeTokens.s3, ThemeTokens.s1, ThemeTokens.s3, ThemeTokens.s2),
              child: Text(slash ? 'Insert' : 'Link to', style: t.small.copyWith(color: t.textFaint)),
            ),
            ...rows,
          ],
        ),
      ),
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({super.key, required this.selected, required this.onTap, required this.onHover, required this.child});
  final bool selected;
  final VoidCallback onTap, onHover;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => onHover(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3),
          decoration: BoxDecoration(
            color: selected ? t.selected : null,
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
          ),
          child: child,
        ),
      ),
    );
  }
}

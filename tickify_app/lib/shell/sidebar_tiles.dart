// The workspace's views at the top of the sidebar, as a row of tiles.
part of 'sidebar.dart';

/// The workspace's views, side by side: each a tile with its glyph (pinned, as a browser pins the sites you live
/// in). What a tile is shows when the pointer rests on it; a badge says something is waiting there.
class _TileRow extends StatelessWidget {
  const _TileRow({required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: ThemeTokens.s2, bottom: ThemeTokens.s1),
    child: Row(
      key: const ValueKey('sidebar-tiles'),
      children: [
        for (final (k, tile) in tiles.indexed) ...[if (k > 0) const SizedBox(width: _tileGap), Expanded(child: tile)],
      ],
    ),
  );
}

/// The gap between two tiles.
const _tileGap = 6.0;

/// What a tile says under the pointer: its name, and what it counts.
String tileTip(SidebarEntry e) {
  final n = e.count ?? 0, badge = e.badge ?? 0;
  return switch (e.target) {
    NeedsAttentionTarget() => n == 0 ? e.label : '${e.label} · $n in review',
    AgentsTarget() => n == 0 ? e.label : '${e.label} · $n working',
    LibraryTarget() => n == 0 ? e.label : '${e.label} · $n ${n == 1 ? 'document' : 'documents'}',
    AllIssuesTarget() =>
      n == 0 && badge == 0 ? e.label : '${e.label} · $n open${badge == 0 ? '' : ', $badge in Triage'}',
    _ => e.label,
  };
}

/// One of the workspace's views: its glyph on a soft tile; the accent and a wash while its page is open; a badge at
/// its corner when something waits there.
class _SidebarTile extends StatefulWidget {
  const _SidebarTile({
    super.key,
    required this.entry,
    required this.selected,
    required this.highlighted,
    required this.onTap,
  });
  final SidebarEntry entry;
  final bool selected, highlighted;
  final VoidCallback? onTap;

  @override
  State<_SidebarTile> createState() => _SidebarTileState();
}

class _SidebarTileState extends State<_SidebarTile> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final e = widget.entry;
    final badge = e.badge ?? 0;
    // At rest a tile is a faint wash on the frame, so the row reads as five places; under the pointer it lifts.
    final rest = t.text.withValues(alpha: t.brightness == Brightness.dark ? .045 : .04);
    final bg = widget.selected ? t.selected : (_hover || widget.highlighted ? t.hover : rest);
    final color = widget.selected ? t.accent : (_hover ? t.text : t.textDim);
    return TTooltip(
      message: tileTip(e),
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Semantics(
            button: true,
            selected: widget.selected,
            label: tileTip(e),
            child: AnimatedContainer(
              duration: ThemeTokens.quick,
              height: 36,
              decoration: BoxDecoration(
                color: bg,
                border: widget.highlighted ? Border.all(color: t.accent.withValues(alpha: 0.55), width: 1.5) : null,
                borderRadius: BorderRadius.circular(ThemeTokens.radius + 1),
              ),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Center(
                    child: SizedBox.square(dimension: 16, child: CustomPaint(painter: _GlyphPainter(e.target!, color))),
                  ),
                  if (badge > 0)
                    Positioned(
                      top: 3,
                      right: 3,
                      child: _TileBadge(
                        key: ValueKey('tile-badge-${e.label}'),
                        count: badge,
                        quiet: e.target is AllIssuesTarget,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A tile's badge: how many, on the accent; [quiet] (Issues in Triage: to sort, not urgent) is an outline instead.
class _TileBadge extends StatelessWidget {
  const _TileBadge({super.key, required this.count, this.quiet = false});
  final int count;
  final bool quiet;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      height: 14,
      constraints: const BoxConstraints(minWidth: 14),
      padding: const EdgeInsets.symmetric(horizontal: 3.5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: quiet ? t.chrome : t.accent,
        border: quiet ? Border.all(color: t.textFaint.withValues(alpha: .7)) : null,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        count > 99 ? '99+' : '$count',
        style: t.small.copyWith(
          fontSize: 9,
          height: 1,
          fontWeight: FontWeight.w700,
          color: quiet ? t.textDim : t.onAccent,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}

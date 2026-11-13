import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import 'editing_rules.dart';

/// A document's table of contents, as in Linear: at rest, a quiet rail of dashes at the page's right edge (one per
/// heading, shorter for deeper ones, the section being read drawn brighter); hovered, the outline itself, to jump to a
/// heading.
class DocumentOutline extends StatefulWidget {
  /// Shows [entries]; [current] is the one being read.
  const DocumentOutline({super.key, required this.entries, required this.current, required this.onPick});

  /// The headings.
  final List<OutlineEntry> entries;

  /// Which entry the reader is in, or null above the first.
  final ValueListenable<int?> current;

  /// Jumps to an entry.
  final ValueChanged<OutlineEntry> onPick;

  @override
  State<DocumentOutline> createState() => _DocumentOutlineState();
}

class _DocumentOutlineState extends State<DocumentOutline> {
  var _open = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final top = widget.entries.map((e) => e.level).reduce(math.min);
    return MouseRegion(
      onEnter: (_) => setState(() => _open = true),
      onExit: (_) => setState(() => _open = false),
      child: ValueListenableBuilder(
        valueListenable: widget.current,
        builder: (context, current, _) => AnimatedSwitcher(
          duration: ThemeTokens.quick,
          layoutBuilder: (shown, gone) => Stack(alignment: Alignment.centerRight, children: [...gone, ?shown]),
          child: _open ? _panel(t, top, current) : _rail(t, top, current),
        ),
      ),
    );
  }

  /// The dashes: right-aligned, 16 wide for the top level and 4 shorter for each level below.
  Widget _rail(ThemeTokens t, int top, int? current) => Padding(
    key: const ValueKey('outline-rail'),
    padding: const EdgeInsets.all(ThemeTokens.s3),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (k, e) in widget.entries.indexed)
          Container(
            width: math.max(6, 16 - (e.level - top) * 4.0),
            height: 2,
            margin: const EdgeInsets.symmetric(vertical: 3),
            decoration: BoxDecoration(
              color: k == current ? t.textDim : t.textFaint.withValues(alpha: .55),
              borderRadius: BorderRadius.circular(1),
            ),
          ),
      ],
    ),
  );

  Widget _panel(ThemeTokens t, int top, int? current) => Container(
    key: const ValueKey('outline'),
    width: 248,
    constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .6),
    padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
    decoration: BoxDecoration(
      color: t.surface,
      border: Border.all(color: t.border),
      borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
      boxShadow: ThemeTokens.popoverShadow,
    ),
    child: ListView(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      children: [
        for (final (k, e) in widget.entries.indexed)
          _OutlineRow(
            key: ValueKey('outline-${e.block}'),
            text: e.text,
            indent: (e.level - top) * ThemeTokens.s4,
            current: k == current,
            onTap: () {
              setState(() => _open = false);
              widget.onPick(e);
            },
          ),
      ],
    ),
  );
}

class _OutlineRow extends StatefulWidget {
  const _OutlineRow({super.key, required this.text, required this.indent, required this.current, required this.onTap});
  final String text;
  final double indent;
  final bool current;
  final VoidCallback onTap;

  @override
  State<_OutlineRow> createState() => _OutlineRowState();
}

class _OutlineRowState extends State<_OutlineRow> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2),
          padding: EdgeInsets.fromLTRB(ThemeTokens.s3 + widget.indent, 5, ThemeTokens.s3, 5),
          decoration: BoxDecoration(
            color: _hover ? t.hover : null,
            borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
          ),
          child: Text(
            widget.text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.body.copyWith(
              color: widget.current ? t.text : t.textDim,
              fontWeight: widget.current ? FontWeight.w500 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }
}

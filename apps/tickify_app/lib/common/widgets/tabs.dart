/// Tabs: pill tabs and the underlined tab bar.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// One tab of a [TTabBar].
class TTab {
  /// Creates a tab.
  const TTab(this.label, {this.count});

  /// The text.
  final String label;

  /// A count shown after the text.
  final int? count;
}

/// Tabs as pills: the selected one raised (a soft fill and hairline), counts in small badges, hover tinted.
class TPillTabs extends StatelessWidget {
  /// Creates the tabs.
  const TPillTabs({super.key, required this.tabs, required this.selected, required this.onSelect});

  /// The tabs.
  final List<TTab> tabs;

  /// The selected index.
  final int selected;

  /// A tab was chosen.
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (k, tab) in tabs.indexed) ...[
          if (k > 0) const SizedBox(width: ThemeTokens.s1),
          _PillTab(key: ValueKey('tab-${tab.label}'), tab: tab, selected: k == selected, onTap: () => onSelect(k)),
        ],
      ],
    );
  }
}

class _PillTab extends StatefulWidget {
  const _PillTab({super.key, required this.tab, required this.selected, required this.onTap});
  final TTab tab;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_PillTab> createState() => _PillTabState();
}

class _PillTabState extends State<_PillTab> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final on = widget.selected;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4),
          decoration: BoxDecoration(
            color: on ? Color.alphaBlend(t.hover, t.raised) : (_hover ? t.hover : const Color(0x00000000)),
            border: Border.all(color: on ? t.border : const Color(0x00000000)),
            borderRadius: BorderRadius.circular(ThemeTokens.radius),
            boxShadow: on ? const [BoxShadow(color: Color(0x1A000000), blurRadius: 2, offset: Offset(0, 1))] : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.tab.label,
                style: t.body.copyWith(
                  color: on ? t.text : t.textDim,
                  fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                ),
              ),
              if (widget.tab.count != null) ...[
                const SizedBox(width: ThemeTokens.s2 + 2),
                Container(
                  constraints: const BoxConstraints(minWidth: 18),
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: on ? t.accent.withValues(alpha: .16) : t.hover,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '${widget.tab.count}',
                    textAlign: TextAlign.center,
                    style: t.small.copyWith(
                      fontSize: 10.5,
                      color: on ? t.accent : t.textFaint,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Page tabs: [TPillTabs] on a band with a hairline under it, [trailing] (the tab's main action) at the right.
class TTabBar extends StatelessWidget {
  /// Creates the tab bar.
  const TTabBar({super.key, required this.tabs, required this.selected, required this.onSelect, this.trailing});

  /// The tabs.
  final List<TTab> tabs;

  /// The selected index.
  final int selected;

  /// A tab was chosen.
  final ValueChanged<int> onSelect;

  /// Actions at the right.
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s6 - 4, ThemeTokens.s2, ThemeTokens.s6, ThemeTokens.s3),
      child: SizedBox(
        height: 32,
        child: Row(
          children: [
            TPillTabs(tabs: tabs, selected: selected, onSelect: onSelect),
            const Spacer(),
            ?trailing,
          ],
        ),
      ),
    );
  }
}

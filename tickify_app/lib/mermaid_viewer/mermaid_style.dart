/// How diagrams look: Mermaid's `base` theme colored from the app's theme, so a diagram reads as part of the page
/// (accent-tinted nodes on the card, quiet lines, the app's font) in light and dark.
library;

import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../data/platform.dart';

/// [color] as `#rrggbb` (Mermaid's color functions want solid hex).
String hexColor(Color color) {
  String two(double v) => (v * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
  return '#${two(color.r)}${two(color.g)}${two(color.b)}';
}

/// [color] at [amount] (0–1) over [base], as one solid color.
Color mix(Color color, Color base, double amount) => Color.alphaBlend(color.withValues(alpha: amount), base);

/// What a diagram card is filled with: one step above the page.
Color mermaidCanvas(ThemeTokens t) => t.raised;

/// The Mermaid theme for [t]: nodes tinted with the accent on the card's color ([canvas], the card by default),
/// sub-groups a shade off it, notes warm, lines and labels in the page's quieter text colors.
MermaidTheme mermaidTheme(ThemeTokens t, {Color? canvas}) {
  final bg = canvas ?? mermaidCanvas(t);
  final dark = t.brightness == Brightness.dark;
  String tint(Color c, double a) => hexColor(mix(c, bg, a));
  final node = tint(t.accent, dark ? .16 : .09), nodeBorder = tint(t.accent, dark ? .62 : .5);
  final second = tint(t.info, dark ? .16 : .1), secondBorder = tint(t.info, dark ? .55 : .45);
  final group = tint(t.text, dark ? .035 : .03), groupBorder = tint(t.text, dark ? .16 : .14);
  final note = tint(t.warning, dark ? .14 : .12), noteBorder = tint(t.warning, dark ? .5 : .45);
  final text = hexColor(t.text), dim = hexColor(mix(t.textDim, bg, 1)), line = tint(t.textDim, dark ? .75 : .7);
  final surface = hexColor(bg);
  return MermaidTheme(
    dark: dark,
    variables: {
      'fontFamily': 'Inter, -apple-system, BlinkMacSystemFont, "Helvetica Neue", sans-serif',
      'fontSize': '14px',
      'background': surface,
      'primaryColor': node,
      'primaryBorderColor': nodeBorder,
      'primaryTextColor': text,
      'secondaryColor': second,
      'secondaryBorderColor': secondBorder,
      'secondaryTextColor': text,
      'tertiaryColor': group,
      'tertiaryBorderColor': groupBorder,
      'tertiaryTextColor': dim,
      'mainBkg': node,
      'nodeBorder': nodeBorder,
      'nodeTextColor': text,
      'textColor': text,
      'titleColor': text,
      'lineColor': line,
      'clusterBkg': group,
      'clusterBorder': groupBorder,
      'edgeLabelBackground': surface,
      'noteBkgColor': note,
      'noteBorderColor': noteBorder,
      'noteTextColor': text,
      'actorBkg': node,
      'actorBorder': nodeBorder,
      'actorTextColor': text,
      'actorLineColor': line,
      'signalColor': line,
      'signalTextColor': text,
      'labelBoxBkgColor': group,
      'labelBoxBorderColor': groupBorder,
      'labelTextColor': text,
      'loopTextColor': dim,
      'activationBkgColor': second,
      'activationBorderColor': secondBorder,
      'sequenceNumberColor': surface,
      'altBackground': group,
    },
    // Softer corners on square boxes (rounded and stadium shapes keep theirs), finer strokes than Mermaid's defaults,
    // edge labels small and dim.
    css:
        '''
.node rect.basic:not([rx]), .node rect.basic[rx="0"] { rx: 6px; ry: 6px; }
.node rect, .node polygon, .node circle, .node ellipse, .node path { stroke-width: 1.25px; }
.cluster rect { rx: 10px; ry: 10px; stroke-width: 1px; }
.cluster-label, .cluster text { font-weight: 600; }
.edgePath .path, .flowchart-link { stroke-width: 1.5px; }
.edgeLabel, .edgeLabel p { font-size: 12px; color: $dim; }
.actor { stroke-width: 1.25px; }
.note { stroke-width: 1px; }
''',
  );
}

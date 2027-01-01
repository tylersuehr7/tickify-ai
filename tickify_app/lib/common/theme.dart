import 'package:flutter/widgets.dart';

/// Design tokens for one appearance (TDP TD-13): colors, spacing, radii and text styles.
final class ThemeTokens {
  /// Creates tokens.
  const ThemeTokens({
    required this.brightness,
    required this.chrome,
    required this.bg,
    required this.surface,
    required this.raised,
    required this.hover,
    required this.selected,
    required this.border,
    required this.text,
    required this.textDim,
    required this.textFaint,
    required this.accent,
    required this.danger,
    required this.warning,
    required this.success,
    required this.info,
  });

  /// Light or dark.
  final Brightness brightness;

  /// The window frame the sidebar sits on and the canvas floats over (Arc-style).
  final Color chrome;

  /// The content canvas: the rounded sheet that holds the main view.
  final Color bg;

  /// Popovers, dialogs and sticky bars: one step above the canvas.
  final Color surface;

  /// Cards, inputs, popovers.
  final Color raised;

  /// Row hover.
  final Color hover;

  /// Selected row.
  final Color selected;

  /// Hairlines.
  final Color border;

  /// Primary text.
  final Color text;

  /// Secondary text.
  final Color textDim;

  /// Tertiary text, placeholders.
  final Color textFaint;

  /// Brand accent: focus, primary buttons, links.
  final Color accent;

  /// Urgent, errors.
  final Color danger;

  /// Warnings, in progress.
  final Color warning;

  /// Done.
  final Color success;

  /// In review, info.
  final Color info;

  /// These tokens with [color] as the accent (and the selection tint made from it).
  ThemeTokens withAccent(Color color) => color == accent
      ? this
      : ThemeTokens(
          brightness: brightness,
          chrome: chrome,
          bg: bg,
          surface: surface,
          raised: raised,
          hover: hover,
          selected: color.withValues(alpha: brightness == Brightness.dark ? .18 : .12),
          border: border,
          text: text,
          textDim: textDim,
          textFaint: textFaint,
          accent: color,
          danger: danger,
          warning: warning,
          success: success,
          info: info,
        );

  /// These tokens with the frame, canvas and surfaces made from [tint]'s hue and saturation, at the same lightness
  /// steps as the theme's own (so text, borders and the accent keep their contrast); null keeps them.
  ThemeTokens withBackground(Color? tint) {
    if (tint == null) return this;
    final hsl = HSLColor.fromColor(tint);
    Color tone(double sat, double light) =>
        HSLColor.fromAHSL(1, hsl.hue, (hsl.saturation * sat).clamp(0, 1), light).toColor();
    final dark = brightness == Brightness.dark;
    return ThemeTokens(
      brightness: brightness,
      // Dark tints need more saturation than light ones to read at all at these lightnesses.
      chrome: dark ? tone(.6, .07) : tone(.4, .9),
      bg: dark ? tone(.26, .11) : const Color(0xFFFFFFFF),
      surface: dark ? tone(.24, .14) : const Color(0xFFFFFFFF),
      raised: dark ? tone(.24, .14) : tone(.3, .97),
      hover: hover,
      selected: selected,
      border: border,
      text: text,
      textDim: textDim,
      textFaint: textFaint,
      accent: accent,
      danger: danger,
      warning: warning,
      success: success,
      info: info,
    );
  }

  /// Text on the accent (a primary button's label): white, as the app's accents have always had, or ink on a light
  /// accent (white, yellow) where white would wash out.
  Color get onAccent => accent.computeLuminance() > .5 ? const Color(0xFF14151A) : const Color(0xFFFFFFFF);

  /// Spacing scale.
  static const double s1 = 2, s2 = 4, s3 = 8, s4 = 12, s5 = 16, s6 = 24;

  /// Corner radii: controls, cards and popovers.
  static const double radius = 8, radiusLg = 12;

  /// The canvas's corner radius.
  static const double radiusCanvas = 16;

  /// The gap between the canvas and the window edge.
  static const double canvasInset = 6;

  /// The strip along the top of the sidebar: the macOS window buttons, then the toolbar (the sidebar's toggle, Back,
  /// Forward, search). With the sidebar folded away it is the room the canvas leaves above itself for them.
  static const double titlebar = 40;

  /// How wide the sidebar is.
  static const double sidebarWidth = 232;

  /// Room at the left of the top strip for the macOS window buttons (the native side centres them in it): where the
  /// toolbar starts. Its first glyph is as far from the last window button as the first one is from the window's
  /// edge.
  static const double windowButtons = 82;

  /// Fast, subtle transitions (hover, focus).
  static const Duration quick = Duration(milliseconds: 110);

  /// How long the sidebar takes to fold away or come back.
  static const Duration sidebarMotion = Duration(milliseconds: 220);

  /// Popover shadow: a tight contact shadow under a wide soft one.
  static const List<BoxShadow> popoverShadow = [
    BoxShadow(color: Color(0x33000000), blurRadius: 4, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x55000000), blurRadius: 40, spreadRadius: -4, offset: Offset(0, 16)),
  ];

  /// Canvas shadow: lifts the sheet off the frame.
  static const List<BoxShadow> canvasShadow = [
    BoxShadow(color: Color(0x1F000000), blurRadius: 2, offset: Offset(0, 1)),
    BoxShadow(color: Color(0x26000000), blurRadius: 24, offset: Offset(0, 6)),
  ];

  /// Row height for dense lists.
  static const double rowHeight = 34;

  /// Inter: drawn for screens at small sizes, with tabular figures (bundled in `assets/fonts`).
  static const _family = 'Inter';

  /// Inter Display: Inter's cut for large sizes, for page titles.
  static const _display = 'InterDisplay';

  /// Body text.
  TextStyle get body => TextStyle(
    fontFamily: _family,
    fontFamilyFallback: const ['.AppleSystemUIFont'],
    fontSize: 13,
    height: 1.38,
    letterSpacing: -0.1,
    // The extra line height split evenly above and below the glyphs, so text sits centered in its line box and
    // lines up with the icons beside it.
    leadingDistribution: TextLeadingDistribution.even,
    color: text,
    decoration: TextDecoration.none,
  );

  /// Secondary body text.
  TextStyle get dim => body.copyWith(color: textDim);

  /// Small labels.
  TextStyle get small => body.copyWith(fontSize: 11, letterSpacing: 0.05, color: textDim);

  /// Section titles.
  TextStyle get heading => body.copyWith(fontSize: 14, fontWeight: FontWeight.w600, letterSpacing: -0.2);

  /// Page titles.
  TextStyle get title =>
      body.copyWith(fontFamily: _display, fontSize: 24, fontWeight: FontWeight.w700, height: 1.2, letterSpacing: -0.4);

  /// IDs and code.
  ///
  /// Menlo sits higher in its line box than Inter: at the body's line height its capitals and figures center about a
  /// pixel above Inter's, so an ID looks raised beside the title in a row. The taller line box lowers them to Inter's
  /// center (measured: within 0.15px at 12px). Text set in lines (code blocks, inline code, diffs) passes its own
  /// height.
  TextStyle get mono => body.copyWith(
    fontFamily: 'Menlo',
    fontSize: 12,
    height: 1.6,
    color: textDim,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// The dark appearance: a deep ink frame with a lighter canvas floating on it.
  static const dark = ThemeTokens(
    brightness: Brightness.dark,
    chrome: Color(0xFF0C0D12),
    bg: Color(0xFF17181E),
    surface: Color(0xFF1E1F26),
    raised: Color(0xFF1E1F26),
    hover: Color(0x0FFFFFFF),
    selected: Color(0x2E8C7DFF),
    border: Color(0x17FFFFFF),
    text: Color(0xFFECECF0),
    textDim: Color(0xFF9195A1),
    textFaint: Color(0xFF626673),
    accent: Color(0xFF8B7DFF),
    danger: Color(0xFFF2635F),
    warning: Color(0xFFF2C14E),
    success: Color(0xFF51C58D),
    info: Color(0xFF58BBD2),
  );

  /// The light appearance: a soft lavender frame with a white canvas.
  static const light = ThemeTokens(
    brightness: Brightness.light,
    chrome: Color(0xFFE6E5F0),
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFFFFFFF),
    raised: Color(0xFFF6F6F9),
    hover: Color(0x0D1B1C3F),
    selected: Color(0x1F5E4FE0),
    border: Color(0x14161830),
    text: Color(0xFF1A1B22),
    textDim: Color(0xFF686C78),
    textFaint: Color(0xFFA2A6B1),
    accent: Color(0xFF5B4BE0),
    danger: Color(0xFFD64545),
    warning: Color(0xFFC99700),
    success: Color(0xFF2A9962),
    info: Color(0xFF2788A3),
  );
}

/// Provides [ThemeTokens] to the tree.
class TickifyTheme extends InheritedWidget {
  /// Creates the theme.
  const TickifyTheme({super.key, required this.tokens, required super.child});

  /// The tokens.
  final ThemeTokens tokens;

  /// The nearest tokens (dark if none).
  static ThemeTokens of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TickifyTheme>()?.tokens ?? ThemeTokens.dark;

  @override
  bool updateShouldNotify(TickifyTheme old) => old.tokens != tokens;
}

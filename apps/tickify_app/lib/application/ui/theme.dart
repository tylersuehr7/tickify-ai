import 'package:flutter/widgets.dart';

/// Design tokens for one appearance (TDP TD-13): colors, spacing, radii and text styles.
final class TickityThemeTokens {
  /// Creates tokens.
  const TickityThemeTokens({
    required this.brightness,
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

  /// Window background.
  final Color bg;

  /// Sidebar and panels.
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

  /// Spacing scale.
  static const double s1 = 2, s2 = 4, s3 = 8, s4 = 12, s5 = 16, s6 = 24;

  /// Corner radii.
  static const double radius = 4, radiusLg = 6;

  /// Row height for dense lists.
  static const double rowHeight = 34;

  static const _family = '.AppleSystemUIFont';

  /// Body text.
  TextStyle get body =>
      TextStyle(fontFamily: _family, fontSize: 13, height: 1.35, color: text, decoration: TextDecoration.none);

  /// Secondary body text.
  TextStyle get dim => body.copyWith(color: textDim);

  /// Small labels.
  TextStyle get small => body.copyWith(fontSize: 11, color: textDim);

  /// Section titles.
  TextStyle get heading => body.copyWith(fontSize: 15, fontWeight: FontWeight.w600);

  /// Page titles.
  TextStyle get title => body.copyWith(fontSize: 20, fontWeight: FontWeight.w600, height: 1.25);

  /// IDs and code.
  TextStyle get mono => body.copyWith(
    fontFamily: 'Menlo',
    fontSize: 12,
    color: textDim,
    fontFeatures: const [FontFeature.tabularFigures()],
  );

  /// The dark appearance.
  static const dark = TickityThemeTokens(
    brightness: Brightness.dark,
    bg: Color(0xFF101114),
    surface: Color(0xFF16171B),
    raised: Color(0xFF1C1D22),
    hover: Color(0xFF202128),
    selected: Color(0xFF26263A),
    border: Color(0xFF2A2C33),
    text: Color(0xFFE6E6E9),
    textDim: Color(0xFF8A8F98),
    textFaint: Color(0xFF5E626B),
    accent: Color(0xFF7C6CF2),
    danger: Color(0xFFEB5757),
    warning: Color(0xFFF2C94C),
    success: Color(0xFF4CB782),
    info: Color(0xFF4FB0C6),
  );

  /// The light appearance.
  static const light = TickityThemeTokens(
    brightness: Brightness.light,
    bg: Color(0xFFFFFFFF),
    surface: Color(0xFFF7F7F8),
    raised: Color(0xFFFFFFFF),
    hover: Color(0xFFF0F0F2),
    selected: Color(0xFFE9E7FB),
    border: Color(0xFFE4E5E8),
    text: Color(0xFF1B1C1F),
    textDim: Color(0xFF6B6F76),
    textFaint: Color(0xFFA0A4AB),
    accent: Color(0xFF5E4FE0),
    danger: Color(0xFFD64545),
    warning: Color(0xFFD9A400),
    success: Color(0xFF2F9E6A),
    info: Color(0xFF2B8FA8),
  );
}

/// Provides [TickityThemeTokens] to the tree.
class TickifyTheme extends InheritedWidget {
  /// Creates the theme.
  const TickifyTheme({super.key, required this.tokens, required super.child});

  /// The tokens.
  final TickityThemeTokens tokens;

  /// The nearest tokens (dark if none).
  static TickityThemeTokens of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TickifyTheme>()?.tokens ?? TickityThemeTokens.dark;

  @override
  bool updateShouldNotify(TickifyTheme old) => old.tokens != tokens;
}

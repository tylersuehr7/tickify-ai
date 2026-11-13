/// How a note's text is set: the sizes of its title, headings, body and code, and the body's line height. The reader
/// sets them in Settings › Editor; documents, overviews, milestones and issues are drawn with them, read and edited.
library;

import 'package:flutter/widgets.dart';

import '../theme.dart';

/// One size Settings can change, and the range it allows.
enum ProseSize {
  /// The note's title: a document's `# Title`, an issue's, project's or milestone's name.
  title('Title', 18, 40),

  /// `#` headings.
  heading1('Heading 1', 14, 34),

  /// `##` headings.
  heading2('Heading 2', 12, 28),

  /// `###` headings.
  heading3('Heading 3', 12, 24),

  /// Paragraphs, lists, quotes, tables.
  body('Body', 11, 20),

  /// Code blocks.
  code('Code', 10, 18);

  const ProseSize(this.label, this.min, this.max);

  /// What Settings calls it.
  final String label;

  /// The smallest and largest it can be.
  final double min, max;
}

/// The line heights Settings offers, tightest first (1.38 is the app's own).
const proseLineHeights = [1.2, 1.3, 1.38, 1.5, 1.6, 1.75, 2.0];

/// The sizes a note's text is set in (logical pixels) and its body's line height.
@immutable
final class ProseStyle {
  /// Creates a style; the defaults are the app's own.
  const ProseStyle({
    this.title = 24,
    this.heading1 = 20,
    this.heading2 = 16,
    this.heading3 = 14,
    this.body = 13,
    this.code = 12,
    this.lineHeight = 1.38,
  });

  /// The app's own style.
  static const standard = ProseStyle();

  /// The title size.
  final double title;

  /// The heading sizes, `#` to `###`.
  final double heading1, heading2, heading3;

  /// The body size.
  final double body;

  /// The code block size.
  final double code;

  /// The body's line height, a multiple of its size.
  final double lineHeight;

  /// The size [s] is set to.
  double sizeOf(ProseSize s) => switch (s) {
    ProseSize.title => title,
    ProseSize.heading1 => heading1,
    ProseSize.heading2 => heading2,
    ProseSize.heading3 => heading3,
    ProseSize.body => body,
    ProseSize.code => code,
  };

  /// The size of a heading at [level] (`#` is 1); deeper than `###`, the body's.
  double headingSize(int level) => switch (level) {
    1 => heading1,
    2 => heading2,
    3 => heading3,
    _ => body,
  };

  /// This style with [s] set to [value] (kept in its range).
  ProseStyle withSize(ProseSize s, double value) {
    final v = value.clamp(s.min, s.max).toDouble();
    return ProseStyle(
      title: s == ProseSize.title ? v : title,
      heading1: s == ProseSize.heading1 ? v : heading1,
      heading2: s == ProseSize.heading2 ? v : heading2,
      heading3: s == ProseSize.heading3 ? v : heading3,
      body: s == ProseSize.body ? v : body,
      code: s == ProseSize.code ? v : code,
      lineHeight: lineHeight,
    );
  }

  /// This style with the body's line height [value] (one of [proseLineHeights]; another is taken as the nearest).
  ProseStyle withLineHeight(double value) {
    final nearest = proseLineHeights.reduce((a, b) => (a - value).abs() <= (b - value).abs() ? a : b);
    return ProseStyle(
      title: title,
      heading1: heading1,
      heading2: heading2,
      heading3: heading3,
      body: body,
      code: code,
      lineHeight: nearest,
    );
  }

  /// Paragraph text in [t]'s colors.
  TextStyle bodyStyle(ThemeTokens t) => t.body.copyWith(fontSize: body, height: lineHeight);

  /// A heading at [level] in [t]'s colors.
  TextStyle headingStyle(ThemeTokens t, int level) =>
      t.body.copyWith(fontSize: headingSize(level), fontWeight: FontWeight.w600);

  /// The note's title in [t]'s colors.
  TextStyle titleStyle(ThemeTokens t) => t.title.copyWith(fontSize: title);

  /// Code blocks in [t]'s colors.
  TextStyle codeStyle(ThemeTokens t) => t.mono.copyWith(fontSize: code, height: lineHeight);

  /// For the settings file.
  Map<String, Object> toJson() => {for (final s in ProseSize.values) s.name: sizeOf(s), 'lineHeight': lineHeight};

  /// From the settings file: anything missing, unreadable or out of range is the app's own.
  factory ProseStyle.fromJson(Object? json) {
    var out = standard;
    if (json is! Map) return out;
    for (final s in ProseSize.values) {
      if (json[s.name] case final num v) out = out.withSize(s, v.toDouble());
    }
    if (json['lineHeight'] case final num v) out = out.withLineHeight(v.toDouble());
    return out;
  }

  @override
  bool operator ==(Object other) =>
      other is ProseStyle &&
      other.title == title &&
      other.heading1 == heading1 &&
      other.heading2 == heading2 &&
      other.heading3 == heading3 &&
      other.body == body &&
      other.code == code &&
      other.lineHeight == lineHeight;

  @override
  int get hashCode => Object.hash(title, heading1, heading2, heading3, body, code, lineHeight);
}

/// Provides the [ProseStyle] notes are drawn with.
class ProseTheme extends InheritedWidget {
  /// Creates the scope.
  const ProseTheme({super.key, required this.style, required super.child});

  /// The style.
  final ProseStyle style;

  /// The nearest style (the app's own if none).
  static ProseStyle of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ProseTheme>()?.style ?? ProseStyle.standard;

  @override
  bool updateShouldNotify(ProseTheme old) => old.style != style;
}

/// A note's title (an issue's, project's or milestone's name) at the title size.
class NoteTitle extends StatelessWidget {
  /// Shows [text].
  const NoteTitle(this.text, {super.key, this.maxLines = 1});

  /// The title.
  final String text;

  /// Lines before an ellipsis; null for as many as it needs.
  final int? maxLines;

  @override
  Widget build(BuildContext context) => Text(
    text,
    maxLines: maxLines,
    overflow: maxLines == null ? null : TextOverflow.ellipsis,
    style: ProseTheme.of(context).titleStyle(TickifyTheme.of(context)),
  );
}

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/common/theme.dart';
import 'package:tickify_app/mermaid_viewer/mermaid_style.dart';

/// Diagrams take their colors from the app's theme.
void main() {
  test('colors go to Mermaid as solid #rrggbb', () {
    expect(hexColor(const Color(0xFF8B7DFF)), '#8b7dff');
    expect(hexColor(const Color(0xFF000000)), '#000000');
    expect(hexColor(mix(const Color(0xFFFFFFFF), const Color(0xFF000000), .5)), '#808080');
    expect(hexColor(mix(const Color(0x00FFFFFF), const Color(0xFF123456), 0)), '#123456');
  });

  test('a theme for each appearance: nodes tinted with the accent on the card, every color solid hex', () {
    final dark = mermaidTheme(ThemeTokens.dark), light = mermaidTheme(ThemeTokens.light);
    expect(dark.dark, isTrue);
    expect(light.dark, isFalse);
    expect(dark, isNot(light));
    expect(dark, mermaidTheme(ThemeTokens.dark)); // the same theme twice is one (the drawings cache by it)
    for (final theme in [dark, light]) {
      for (final MapEntry(:key, :value) in theme.variables.entries) {
        if (key == 'fontFamily' || key == 'fontSize') continue;
        expect(value, matches(RegExp(r'^#[0-9a-f]{6}$')), reason: key);
      }
      expect(theme.variables['fontFamily'], startsWith('Inter'));
    }
    expect(dark.variables['background'], hexColor(mermaidCanvas(ThemeTokens.dark)));
    expect(dark.variables['primaryTextColor'], hexColor(ThemeTokens.dark.text));
    expect(dark.variables['primaryColor'], hexColor(mix(ThemeTokens.dark.accent, ThemeTokens.dark.raised, .16)));
    // A different accent, a different theme.
    expect(mermaidTheme(ThemeTokens.dark.withAccent(const Color(0xFF51C58D))), isNot(dark));
  });

  test('a shared page draws on white', () {
    final page = mermaidTheme(ThemeTokens.light, canvas: const Color(0xFFFFFFFF));
    expect(page.variables['background'], '#ffffff');
    expect(page.variables['edgeLabelBackground'], '#ffffff');
  });
}

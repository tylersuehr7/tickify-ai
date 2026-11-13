import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/common/markdown/prose_style.dart';

/// The sizes notes' text is set in, as Settings › Editor changes and saves them.
void main() {
  test('the app\'s own style: the sizes notes have always had', () {
    const s = ProseStyle.standard;
    expect([for (final k in ProseSize.values) s.sizeOf(k)], [24, 20, 16, 14, 13, 12]);
    expect(s.lineHeight, 1.38);
    expect([for (var level = 1; level <= 6; level++) s.headingSize(level)], [20, 16, 14, 13, 13, 13]);
  });

  test('a size stays in its range; a line height snaps to one Settings offers', () {
    const s = ProseStyle.standard;
    expect(s.withSize(ProseSize.body, 15).body, 15);
    expect(s.withSize(ProseSize.body, 99).body, ProseSize.body.max);
    expect(s.withSize(ProseSize.title, 2).title, ProseSize.title.min);
    expect(s.withSize(ProseSize.heading2, 18).heading1, 20); // the others are kept
    expect(s.withLineHeight(1.5).lineHeight, 1.5);
    expect(s.withLineHeight(1.44).lineHeight, 1.38);
    expect(s.withLineHeight(9).lineHeight, proseLineHeights.last);
  });

  test('saved and read back; anything missing, damaged or out of range is the app\'s own', () {
    final s = ProseStyle.standard.withSize(ProseSize.body, 16).withSize(ProseSize.code, 14).withLineHeight(1.6);
    expect(ProseStyle.fromJson(jsonDecode(jsonEncode(s.toJson()))), s);
    expect(ProseStyle.fromJson(null), ProseStyle.standard);
    expect(ProseStyle.fromJson('nonsense'), ProseStyle.standard);
    expect(
      ProseStyle.fromJson({'body': 'big', 'title': 300, 'lineHeight': 1.75}),
      ProseStyle.standard.withSize(ProseSize.title, ProseSize.title.max).withLineHeight(1.75),
    );
  });
}

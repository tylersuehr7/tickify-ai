import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/markdown/markdown_view.dart';

/// The reading view, as Obsidian and GitHub read a note.
void main() {
  testWidgets('an HTML comment is hidden (a table\'s column widths among them); the table under it shows', (
    tester,
  ) async {
    await tester.pumpWidget(
      const TickifyApp(
        brightness: Brightness.dark,
        home: MarkdownView('Before.\n\n<!-- column widths: 20% 80% -->\n| A | B |\n|---|---|\n| 1 | 2 |\n\nAfter.'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('column widths'), findsNothing);
    expect(find.textContaining('<!--'), findsNothing);
    for (final shown in ['Before.', 'A', 'B', '1', '2', 'After.']) {
      expect(find.textContaining(shown), findsWidgets, reason: shown);
    }
  });
}

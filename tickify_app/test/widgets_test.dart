import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';
import 'package:tickify_app/common/gallery.dart';
import 'package:tickify_app/common/widgets.dart';

void main() {
  for (final b in Brightness.values) {
    testWidgets('gallery renders every component (${b.name})', (tester) async {
      tester.view.physicalSize = const Size(1000, 560);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(TickifyApp(brightness: b, home: const Gallery()));
      expect(find.byType(StatusIcon), findsNWidgets(Gallery.statuses.length));
      expect(find.byType(PriorityIcon), findsNWidgets(5));
      expect(find.byType(TButton), findsNWidgets(4));
      await expectLater(find.byType(Gallery), matchesGoldenFile('goldens/gallery_${b.name}.png'));
    });
  }

  testWidgets('a disabled button ignores taps; an enabled one fires', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      TickifyApp(
        brightness: Brightness.dark,
        home: Row(
          children: [
            TButton('Go', onPressed: () => taps++),
            const TButton('No'),
          ],
        ),
      ),
    );
    await tester.tap(find.text('Go'));
    await tester.tap(find.text('No'));
    expect(taps, 1);
  });

  testWidgets('the input shows its placeholder until typed into', (tester) async {
    await tester.pumpWidget(
      const TickifyApp(
        brightness: Brightness.light,
        home: SizedBox(width: 300, child: TInput(placeholder: 'Search')),
      ),
    );
    expect(find.text('Search'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'abc');
    await tester.pump();
    expect(find.text('Search'), findsNothing);
  });

  testWidgets('a progress bar is filled as far as it says', (tester) async {
    await tester.pumpWidget(
      const TickifyApp(
        brightness: Brightness.dark,
        home: Center(child: TProgress(.5, width: 100)),
      ),
    );
    final fill = find.descendant(of: find.byType(FractionallySizedBox), matching: find.byType(DecoratedBox));
    expect(tester.getSize(fill), const Size(50, 4));
  });
}

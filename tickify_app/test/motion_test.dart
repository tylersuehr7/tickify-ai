import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';

/// An endless animation (an empty state's float) must not keep the app drawing while it cannot be seen (minimized,
/// hidden, in the background); a window that only lost focus, or was restored but not yet called active, still
/// animates.
void main() {
  setUp(() => _Spinner.ticks = 0);

  Future<void> states(WidgetTester tester, List<AppLifecycleState> states) async {
    for (final s in states) {
      tester.binding.handleAppLifecycleStateChanged(s);
      await tester.pump();
    }
  }

  testWidgets('out of sight, animations stop asking for frames; only unfocused, they carry on; back, they run', (
    tester,
  ) async {
    await tester.pumpWidget(const TickifyApp(brightness: Brightness.dark, home: _Spinner()));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'in front: the animation runs');

    // Another app in front, this window still showing: it keeps animating.
    await states(tester, [AppLifecycleState.inactive]);
    var ticks = _Spinner.ticks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(_Spinner.ticks, greaterThan(ticks), reason: 'unfocused but showing');

    // Minimized: nothing.
    await states(tester, [AppLifecycleState.hidden]);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.binding.hasScheduledFrame, isFalse, reason: 'hidden: no frame is asked for');
    ticks = _Spinner.ticks;
    await tester.pump(const Duration(seconds: 1));
    expect(_Spinner.ticks, ticks, reason: 'hidden: it stands still');

    // Back in front.
    await states(tester, [AppLifecycleState.inactive, AppLifecycleState.resumed]);
    ticks = _Spinner.ticks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(_Spinner.ticks, greaterThan(ticks), reason: 'back: it runs again');
    await tester.pumpWidget(const SizedBox()); // ends the endless animation
  });

  // The bug: minimize, restore from the Dock, scroll past the end: the list must spring back into place, whether
  // the system then says the app is in front or leaves it "inactive" (as macOS can).
  for (final after in [
    [AppLifecycleState.inactive],
    [AppLifecycleState.inactive, AppLifecycleState.resumed],
  ]) {
    testWidgets('a list scrolled past its end springs back after minimize and restore (then: ${after.last.name})', (
      tester,
    ) async {
      final c = ScrollController();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        TickifyApp(
          brightness: Brightness.dark,
          home: ListView(
            controller: c,
            physics: const BouncingScrollPhysics(),
            children: [for (var k = 0; k < 50; k++) SizedBox(height: 40, child: Text('$k'))],
          ),
        ),
      );
      await states(tester, [AppLifecycleState.inactive, AppLifecycleState.hidden, ...after]);
      await tester.drag(find.text('3'), const Offset(0, 200));
      await tester.pump();
      expect(c.offset, lessThan(0)); // past the top
      await tester.pumpAndSettle();
      expect(c.offset, 0, reason: 'back into place');
    });
  }
}

/// A widget that animates forever, like the ambient motion of the app's empty states.
class _Spinner extends StatefulWidget {
  const _Spinner();
  static var ticks = 0;

  @override
  State<_Spinner> createState() => _SpinnerState();
}

class _SpinnerState extends State<_Spinner> with SingleTickerProviderStateMixin {
  late final AnimationController _c;

  @override
  void initState() {
    super.initState();
    _c = AnimationController(vsync: this, duration: const Duration(seconds: 1))
      ..addListener(() => _Spinner.ticks++)
      ..repeat();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}

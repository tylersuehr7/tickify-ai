import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/application/application.dart';

/// An endless animation (an empty state's float) must not keep the app drawing while it is not the active app: behind
/// other windows, minimized, in the background. Left open for hours, that is wasted frames (and battery, and GPU).
void main() {
  testWidgets('animations stop asking for frames while the app is not active, and carry on when it is back', (
    tester,
  ) async {
    await tester.pumpWidget(const TickifyApp(brightness: Brightness.dark, home: _Spinner()));
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'active: the animation runs');

    for (final away in [AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      tester.binding.handleAppLifecycleStateChanged(away);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(tester.binding.hasScheduledFrame, isFalse, reason: '$away: no frame is asked for');
      final ticks = _Spinner.ticks;
      await tester.pump(const Duration(seconds: 1));
      expect(_Spinner.ticks, ticks, reason: '$away: the animation stands still');
      if (away == AppLifecycleState.inactive) tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    }

    tester.binding
      ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
      ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(tester.binding.hasScheduledFrame, isTrue, reason: 'back in front: it runs again');
    final ticks = _Spinner.ticks;
    await tester.pump(const Duration(milliseconds: 100));
    expect(_Spinner.ticks, greaterThan(ticks));
    await tester.pumpWidget(const SizedBox()); // ends the endless animation
  });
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

import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// Whether endless ambient motion (drifting light, floating marks) runs: not under `flutter test`, where an animation
/// that never ends never settles, and not when the system asks for reduced motion. Entrances, which end, always run.
bool ambientMotion(BuildContext context) =>
    !Platform.environment.containsKey('FLUTTER_TEST') && !(MediaQuery.maybeDisableAnimationsOf(context) ?? false);

/// [c] turned [degrees] round the colour wheel: the accent's neighbours, for illustrations that follow it.
Color hueShift(Color c, double degrees) {
  final h = HSLColor.fromColor(c);
  return h.withHue((h.hue + degrees) % 360).toColor();
}

/// Animations run only while TickifyAI can be seen. Minimized, hidden or in the background, every ticker below is
/// muted, so nothing asks for new frames: an endless ambient animation (an empty state's float) would otherwise keep
/// the app drawing sixty frames a second for as long as it is left open, spending battery and GPU on a window no one
/// is looking at. A window that is only unfocused ("inactive": another app in front, this one still showing) keeps
/// animating: it can still be scrolled, and its scroll must spring back. Restored from the Dock, macOS can leave the
/// app "inactive" until something else changes; that must not freeze it.
class ActiveAppTickers extends StatefulWidget {
  /// Wraps [child].
  const ActiveAppTickers({super.key, required this.child});

  /// The app.
  final Widget child;

  @override
  State<ActiveAppTickers> createState() => _ActiveAppTickersState();
}

class _ActiveAppTickersState extends State<ActiveAppTickers> {
  var _state = SchedulerBinding.instance.lifecycleState;
  late final AppLifecycleListener _listener;

  @override
  void initState() {
    super.initState();
    _listener = AppLifecycleListener(onStateChange: (s) => setState(() => _state = s));
  }

  @override
  void dispose() {
    _listener.dispose();
    super.dispose();
  }

  /// Whether the window is out of sight.
  bool get _away =>
      _state == AppLifecycleState.hidden || _state == AppLifecycleState.paused || _state == AppLifecycleState.detached;

  @override
  Widget build(BuildContext context) => TickerMode(enabled: !_away, child: widget.child);
}

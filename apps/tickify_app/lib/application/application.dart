import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';

/// The app root: a `WidgetsApp` (no Material) whose theme follows the macOS appearance unless [brightness] is given.
final class TickifyApp extends StatelessWidget {
  /// Creates the app.
  const TickifyApp({super.key, required this.home, this.brightness});

  /// The first screen.
  final Widget home;

  /// Force an appearance (tests); null follows the system.
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: TickityThemeTokens.dark.accent,
      debugShowCheckedModeBanner: false,
      builder: (context, _) {
        final brightness = this.brightness ?? MediaQuery.platformBrightnessOf(context);
        final theme = brightness == Brightness.dark ? TickityThemeTokens.dark : TickityThemeTokens.light;
        return TickifyTheme(
          tokens: theme,
          child: DefaultTextStyle(
            style: theme.body,
            child: ColoredBox(
              color: theme.chrome,
              child: _OverlayRoot(home: home),
            ),
          ),
        );
      },
    );
  }
}

/// Hosts [home] in an [Overlay], which drag and drop needs for the dragged item; rebuilds it when [home] changes.
class _OverlayRoot extends StatefulWidget {
  const _OverlayRoot({required this.home});
  final Widget home;

  @override
  State<_OverlayRoot> createState() => _OverlayRootState();
}

class _OverlayRootState extends State<_OverlayRoot> {
  late final _entry = OverlayEntry(builder: (_) => widget.home);

  @override
  void didUpdateWidget(_OverlayRoot old) {
    super.didUpdateWidget(old);
    if (old.home != widget.home) _entry.markNeedsBuild();
  }

  @override
  Widget build(BuildContext context) => Overlay(initialEntries: [_entry]);
}

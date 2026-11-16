import 'package:flutter/widgets.dart';

import '../common/markdown/prose_style.dart';
import '../common/motion.dart';
import '../common/theme.dart';
import 'settings.dart';

/// The app root: a `WidgetsApp` (no Material) themed from [settings] (appearance, accent), unless [brightness] is
/// given.
final class TickifyApp extends StatelessWidget {
  /// Creates the app.
  const TickifyApp({super.key, required this.home, this.brightness, this.settings});

  /// The first screen.
  final Widget home;

  /// Force an appearance (tests); null follows [settings] (and through it, the system).
  final Brightness? brightness;

  /// Appearance and accent; defaults (in memory) when null.
  final AppSettings? settings;

  @override
  Widget build(BuildContext context) => _Root(home: home, brightness: brightness, settings: settings);
}

class _Root extends StatefulWidget {
  const _Root({required this.home, required this.brightness, required this.settings});
  final Widget home;
  final Brightness? brightness;
  final AppSettings? settings;

  @override
  State<_Root> createState() => _RootState();
}

class _RootState extends State<_Root> {
  late final _settings = widget.settings ?? AppSettings();

  @override
  void dispose() {
    if (widget.settings == null) _settings.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: ThemeTokens.dark.accent,
      debugShowCheckedModeBanner: false,
      // Nothing animates while the app is not the active one (it would keep drawing frames no one sees).
      builder: (context, _) => ActiveAppTickers(
        child: ListenableBuilder(
          listenable: _settings,
          builder: (context, _) {
            final brightness =
                widget.brightness ??
                switch (_settings.mode) {
                  AppearanceMode.light => Brightness.light,
                  AppearanceMode.dark => Brightness.dark,
                  AppearanceMode.system => MediaQuery.platformBrightnessOf(context),
                };
            final base = brightness == Brightness.dark ? ThemeTokens.dark : ThemeTokens.light;
            final finish = _settings.finish; // a finish is a whole look: its tint and accent, over the chosen ones
            final theme = base
                .withBackground(finish?.tint ?? _settings.background.tint)
                .withAccent(finish?.accentOn(brightness) ?? _settings.accent.on(brightness));
            return AppSettingsScope(
              settings: _settings,
              child: TickifyTheme(
                tokens: theme,
                child: ProseTheme(
                  style: _settings.prose,
                  child: DefaultTextStyle(
                    style: theme.body,
                    child: ColoredBox(
                      color: theme.chrome,
                      child: finish == null
                          ? _OverlayRoot(home: widget.home)
                          : Stack(
                              children: [
                                // Under everything: the canvas covers it, the frame shows it.
                                Positioned.fill(
                                  child: IgnorePointer(
                                    child: CustomPaint(
                                      key: ValueKey('finish-paint-${finish.id}'),
                                      painter: finish.frame(dark: brightness == Brightness.dark),
                                    ),
                                  ),
                                ),
                                Positioned.fill(child: _OverlayRoot(home: widget.home)),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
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

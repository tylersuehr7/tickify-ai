// The Appearance section: theme, accent and background pickers.
part of 'settings_page.dart';

/// System / Light / Dark as little windows.
class _ThemeTiles extends StatelessWidget {
  const _ThemeTiles({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        for (final mode in AppearanceMode.values) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('theme-${mode.name}'),
              onTap: () => settings.mode = mode,
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: ThemeTokens.quick,
                    width: 136,
                    height: 88,
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
                      border: Border.all(color: settings.mode == mode ? t.accent : t.border, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(ThemeTokens.radiusLg - 3),
                      child: CustomPaint(painter: _WindowPainter(mode, t.accent, settings.background.tint)),
                    ),
                  ),
                  const SizedBox(height: ThemeTokens.s2),
                  Text(
                    mode.label,
                    style: t.small.copyWith(
                      color: settings.mode == mode ? t.text : t.textDim,
                      fontWeight: settings.mode == mode ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: ThemeTokens.s4),
        ],
      ],
    );
  }
}

/// A miniature of the app: the frame, a few sidebar lines, the canvas. System is half light, half dark.
class _WindowPainter extends CustomPainter {
  _WindowPainter(this.mode, this.accent, this.tint);
  final AppearanceMode mode;
  final Color accent;
  final Color? tint;

  void _window(Canvas canvas, Size size, ThemeTokens k) {
    final w = size.width, h = size.height;
    canvas.drawRect(Offset.zero & size, Paint()..color = k.chrome);
    final line = Paint()..color = k.textFaint.withValues(alpha: .5);
    for (var y = 0; y < 4; y++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(7, 14 + y * 9.0, y == 1 ? 16 : 22, 3.5), const Radius.circular(2)),
        y == 1 ? (Paint()..color = accent) : line,
      );
    }
    final canvasRect = Rect.fromLTWH(w * .3, 5, w * .7 - 5, h - 10);
    canvas.drawRRect(RRect.fromRectAndRadius(canvasRect, const Radius.circular(6)), Paint()..color = k.bg);
    final text = Paint()..color = k.textDim.withValues(alpha: .6);
    for (var y = 0; y < 3; y++) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            canvasRect.left + 8,
            canvasRect.top + 10 + y * 10.0,
            canvasRect.width * (y == 0 ? .5 : .7),
            3.5,
          ),
          const Radius.circular(2),
        ),
        text,
      );
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    switch (mode) {
      case AppearanceMode.light:
        _window(canvas, size, ThemeTokens.light.withBackground(tint));
      case AppearanceMode.dark:
        _window(canvas, size, ThemeTokens.dark.withBackground(tint));
      case AppearanceMode.system:
        _window(canvas, size, ThemeTokens.light.withBackground(tint));
        canvas.save();
        canvas.clipPath(
          Path()
            ..moveTo(size.width * .62, 0)
            ..lineTo(size.width, 0)
            ..lineTo(size.width, size.height)
            ..lineTo(size.width * .38, size.height)
            ..close(),
        );
        _window(canvas, size, ThemeTokens.dark.withBackground(tint));
        canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_WindowPainter old) => old.mode != mode || old.accent != accent || old.tint != tint;
}

/// The accent presets as round swatches; the chosen one is ringed and named.
class _Swatches extends StatelessWidget {
  const _Swatches({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        for (final a in accentPresets) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('accent-${a.id}'),
              onTap: () => settings.accent = a,
              child: AnimatedContainer(
                duration: ThemeTokens.quick,
                width: 30,
                height: 30,
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: settings.finish == null && settings.accent.id == a.id
                        ? a.on(t.brightness)
                        : const Color(0x00000000),
                    width: 2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(color: a.on(t.brightness), shape: BoxShape.circle),
                ),
              ),
            ),
          ),
          const SizedBox(width: ThemeTokens.s2),
        ],
        const SizedBox(width: ThemeTokens.s3),
        Text(settings.accent.name, style: t.dim),
      ],
    );
  }
}

/// The background presets: each swatch is the window colour it gives, with its canvas inside.
class _Backgrounds extends StatelessWidget {
  const _Backgrounds({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        for (final b in backgroundPresets) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('background-${b.id}'),
              onTap: () => settings.background = b,
              child: AnimatedContainer(
                duration: ThemeTokens.quick,
                width: 34,
                height: 34,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: settings.finish == null && settings.background.id == b.id ? t.accent : t.border,
                    width: 2,
                  ),
                ),
                child: ClipOval(
                  child: CustomPaint(
                    painter: _BackgroundSwatch(
                      ThemeTokens.light.withBackground(b.tint),
                      ThemeTokens.dark.withBackground(b.tint),
                    ),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: ThemeTokens.s2),
        ],
        const SizedBox(width: ThemeTokens.s3),
        Text(settings.background.name, style: t.dim),
      ],
    );
  }
}

/// A swatch: the light frame over the dark one, split on the diagonal, so the tint reads in either appearance.
class _BackgroundSwatch extends CustomPainter {
  _BackgroundSwatch(this.light, this.dark);
  final ThemeTokens light, dark;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = dark.chrome);
    canvas.drawPath(
      Path()
        ..moveTo(0, 0)
        ..lineTo(size.width, 0)
        ..lineTo(0, size.height)
        ..close(),
      Paint()..color = light.chrome,
    );
  }

  @override
  bool shouldRepaint(_BackgroundSwatch old) => old.light != light || old.dark != dark;
}

/// The finishes (found by clicking the version five times): each a swatch of its pattern, its name below.
/// Clicking the one in use goes back to the chosen accent and background.
class _Finishes extends StatelessWidget {
  const _Finishes({required this.settings});
  final AppSettings settings;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        for (final f in finishes) ...[
          MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              key: ValueKey('finish-${f.id}'),
              onTap: () => settings.finish = settings.finish?.id == f.id ? null : f,
              child: Column(
                children: [
                  AnimatedContainer(
                    duration: ThemeTokens.quick,
                    width: 64,
                    height: 40,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
                      border: Border.all(color: settings.finish?.id == f.id ? t.accent : t.border, width: 2),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(ThemeTokens.radius - 1),
                      child: CustomPaint(painter: f.swatch()),
                    ),
                  ),
                  const SizedBox(height: ThemeTokens.s2),
                  Text(
                    f.name,
                    style: t.small.copyWith(
                      color: settings.finish?.id == f.id ? t.text : t.textDim,
                      fontWeight: settings.finish?.id == f.id ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: ThemeTokens.s5),
        ],
      ],
    );
  }
}

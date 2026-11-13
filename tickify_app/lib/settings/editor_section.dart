// The Editor section: how notes' text is set (sizes and line height), with a preview.
part of 'settings_page.dart';

/// What the preview shows: a title, each heading, body text and code.
const _proseSample = '''
# Launch plan
## Goals
Ship the **beta** to ten teams by Friday, with `tickify sync` ready. Each team gets a short walkthrough and a
place to report what trips them up.
### Open questions
- Who owns onboarding?
- [ ] Draft the announcement

```
tickify next --claim
```
''';

/// The sizes and line height, each with − and +, beside a preview drawn with them.
class _EditorText extends StatelessWidget {
  const _EditorText({required this.settings});
  final AppSettings settings;

  // Each step starts from the settings as they are now, not as they were drawn: two quick clicks are two steps.
  void _step(ProseSize s, int by) => settings.prose = settings.prose.withSize(s, settings.prose.sizeOf(s) + by);

  void _stepLineHeight(int by) {
    final k = proseLineHeights.indexOf(settings.prose.lineHeight) + by;
    if (k >= 0 && k < proseLineHeights.length) settings.prose = settings.prose.withLineHeight(proseLineHeights[k]);
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final prose = settings.prose;
    final heights = proseLineHeights;
    final h = heights.indexOf(prose.lineHeight);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 260,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final s in ProseSize.values)
                _StepperRow(
                  id: s.name,
                  label: s.label,
                  value: '${prose.sizeOf(s).round()}',
                  changed: prose.sizeOf(s) != ProseStyle.standard.sizeOf(s),
                  onMinus: prose.sizeOf(s) > s.min ? () => _step(s, -1) : null,
                  onPlus: prose.sizeOf(s) < s.max ? () => _step(s, 1) : null,
                ),
              Container(
                height: 1,
                color: t.border,
                margin: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
              ),
              _StepperRow(
                id: 'lineHeight',
                label: 'Line height',
                value: _lineHeightLabel(prose.lineHeight),
                changed: prose.lineHeight != ProseStyle.standard.lineHeight,
                onMinus: h > 0 ? () => _stepLineHeight(-1) : null,
                onPlus: h < heights.length - 1 ? () => _stepLineHeight(1) : null,
              ),
            ],
          ),
        ),
        const SizedBox(width: ThemeTokens.s6),
        Expanded(
          child: Container(
            key: const ValueKey('editor-preview'),
            padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s3, ThemeTokens.s6, ThemeTokens.s4),
            decoration: BoxDecoration(
              color: t.bg,
              border: Border.all(color: t.border),
              borderRadius: BorderRadius.circular(ThemeTokens.radiusLg),
            ),
            // The real renderer, so the preview is what notes will look like.
            child: const MarkdownView(_proseSample, title: true),
          ),
        ),
      ],
    );
  }
}

/// A line height as Settings shows it: `1.38`, `1.5`, `2`.
String _lineHeightLabel(double v) => v.toString().replaceFirst(RegExp(r'\.0$'), '');

/// A label, then − value + (the value accented when it is not the app's own).
class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.id,
    required this.label,
    required this.value,
    required this.changed,
    required this.onMinus,
    required this.onPlus,
  });
  final String id, label, value;
  final bool changed;
  final VoidCallback? onMinus, onPlus;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox(
      height: 34,
      child: Row(
        children: [
          Expanded(child: Text(label, style: t.body)),
          _StepButton(key: ValueKey('editor-$id-minus'), glyph: '−', onTap: onMinus),
          SizedBox(
            width: 48,
            child: Text(
              value,
              key: ValueKey('editor-$id-value'),
              maxLines: 1,
              softWrap: false,
              textAlign: TextAlign.center,
              style: t.body.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
                color: changed ? t.accent : t.text,
                fontWeight: changed ? FontWeight.w600 : FontWeight.w400,
              ),
            ),
          ),
          _StepButton(key: ValueKey('editor-$id-plus'), glyph: '+', onTap: onPlus),
        ],
      ),
    );
  }
}

class _StepButton extends StatefulWidget {
  const _StepButton({super.key, required this.glyph, required this.onTap});
  final String glyph;
  final VoidCallback? onTap;

  @override
  State<_StepButton> createState() => _StepButtonState();
}

class _StepButtonState extends State<_StepButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final enabled = widget.onTap != null;
    return MouseRegion(
      cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          width: 26,
          height: 26,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: enabled && _hover ? t.hover : null,
            border: Border.all(color: t.border),
            borderRadius: BorderRadius.circular(ThemeTokens.radius - 2),
          ),
          child: Text(widget.glyph, style: t.body.copyWith(color: enabled ? t.textDim : t.textFaint, fontSize: 14)),
        ),
      ),
    );
  }
}

import 'dart:async';

import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../data/platform.dart';

/// A builder for [MarkdownView.codeBlock]: ```mermaid blocks are drawn as diagrams.
Widget? diagramBlocks(String language, String code) =>
    language == 'mermaid' ? MermaidDiagram(code, key: ValueKey('mermaid-${code.hashCode}')) : null;

/// The code of a ```mermaid fenced block [text] (one block's Markdown), or null when it is not one.
String? mermaidSource(String text) {
  final m = RegExp(r'^ {0,3}(`{3,}|~{3,})\s*mermaid\s*\n([\s\S]*?)(\n {0,3}\1\s*)?$').firstMatch(text);
  return m?[2];
}

/// The last diagrams drawn, by theme and code, so a note re-rendered (a keystroke elsewhere) does not draw them again.
final _drawn = <String, MermaidImage>{};

/// Mermaid [code] drawn as a diagram, at its own size or smaller to fit. While a new version is being drawn (after
/// [debounce], when it is typed), the last one stays; a mistake in the code shows what Mermaid says about it.
class MermaidDiagram extends StatefulWidget {
  /// Draws [code].
  const MermaidDiagram(this.code, {super.key, this.debounce = Duration.zero});

  /// The diagram's Mermaid source.
  final String code;

  /// How long typing must pause before it is drawn again.
  final Duration debounce;

  @override
  State<MermaidDiagram> createState() => _MermaidDiagramState();
}

class _MermaidDiagramState extends State<MermaidDiagram> {
  MermaidImage? _shown;
  String? _error;
  Timer? _timer;
  var _asked = 0;
  bool? _dark;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dark = TickifyTheme.of(context).brightness == Brightness.dark;
    if (dark != _dark) {
      _dark = dark;
      _draw(now: true);
    }
  }

  @override
  void didUpdateWidget(MermaidDiagram old) {
    super.didUpdateWidget(old);
    if (old.code != widget.code) _draw();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _draw({bool now = false}) {
    _timer?.cancel();
    final key = '${_dark! ? 'dark' : 'light'}\u0000${widget.code}';
    if (_drawn[key] case final hit?) return _show(hit);
    if (now || widget.debounce == Duration.zero) {
      unawaited(_ask(key));
    } else {
      _timer = Timer(widget.debounce, () => unawaited(_ask(key)));
    }
  }

  Future<void> _ask(String key) async {
    final asked = ++_asked;
    final drawn = await renderMermaid(widget.code, dark: _dark!);
    if (!mounted || asked != _asked) return; // a newer version was asked for meanwhile
    if (drawn.png != null) {
      _drawn[key] = drawn;
      if (_drawn.length > 64) _drawn.remove(_drawn.keys.first);
    }
    _show(drawn);
  }

  void _show(MermaidImage drawn) {
    if (!mounted) return;
    setState(() {
      if (drawn.png != null) {
        _shown = drawn;
        _error = null;
      } else {
        _error = drawn.error; // the last good drawing stays above the message
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final shown = _shown;
    return Padding(
      padding: const EdgeInsets.only(bottom: ThemeTokens.s3),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (shown != null)
            FittedBox(
              key: const ValueKey('mermaid-image'),
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Image.memory(shown.png!, width: shown.width, height: shown.height, gaplessPlayback: true),
            )
          else if (_error == null)
            SizedBox(
              height: 48,
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Drawing the diagram…', style: t.dim),
              ),
            ),
          if (_error case final error?)
            Container(
              key: const ValueKey('mermaid-error'),
              margin: const EdgeInsets.only(top: ThemeTokens.s2),
              padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s3, vertical: ThemeTokens.s2),
              decoration: BoxDecoration(
                color: t.danger.withValues(alpha: .08),
                border: Border.all(color: t.danger.withValues(alpha: .35)),
                borderRadius: BorderRadius.circular(ThemeTokens.radius),
              ),
              child: Text(
                'Diagram: ${error.split('\n').where((l) => l.trim().isNotEmpty).take(3).join(' ')}',
                style: t.small.copyWith(color: t.danger),
              ),
            ),
        ],
      ),
    );
  }
}

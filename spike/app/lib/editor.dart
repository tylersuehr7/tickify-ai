// TAI-012: live-styled Markdown in an EditableText. The controller styles the text in place
// (buildTextSpan) and never changes it (PRD ED-6). Throwaway.
//
// Env: TKS_AUTOTYPE=1  type 100 characters mid-document, time each keystroke to its frame, verify the
//                      text round-trips, report, exit. Without it the window stays open for a manual IME check.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const _bg = Color(0xFF16171B), _fg = Color(0xFFE6E6E9), _dim = Color(0xFF8A8F98), _link = Color(0xFF8B95F0);
const _code = Color(0xFFE5A36B), _codeBg = Color(0xFF202127), _done = Color(0xFF6B6F76);

void _report(Map<String, Object?> m) => stdout.writeln('TKS ${jsonEncode(m)}');

/// 500 lines shaped like a long issue: headings, prose, criteria, a fenced block, links, Log lines.
String sampleBody() {
  final lines = <String>['# TAI-999 A long issue for the editor spike', ''];
  var k = 0;
  while (lines.length < 499) {
    k++;
    lines.addAll([
      '## Section $k',
      '',
      'The writer changes one line and leaves every other byte alone; see [[TAI-00$k Atomic writer]] and `apply()` for the retry.',
      'Agents append to the Log, and the app shows it within 200 ms, keeping the selection and the scroll position.',
      '',
      '- [x] Criterion $k.1 passes (test `golden_$k`).',
      '- [ ] Criterion $k.2 is still open, blocked on [[TAI-0${k}0 Something else]].',
      '',
      '```dart',
      'final plan = plan(workspace, SetProperty("TAI-$k", "status", "In Review"), actor, clock);',
      '```',
      '- 2026-11-07 (agent, session tai-m0-1): measured $k things; next is ${k + 1}.',
      '',
    ]);
  }
  return lines.take(500).join('\n');
}

class MarkdownController extends TextEditingController {
  MarkdownController({super.text});
  static final _inline = RegExp(r'(\[\[[^\]]+\]\])|(`[^`]+`)');

  @override
  TextSpan buildTextSpan({required BuildContext context, TextStyle? style, required bool withComposing}) {
    final base = style ?? const TextStyle();
    final composing = value.composing;
    // While an IME is composing, use the stock span so the composing underline shows.
    if (withComposing && composing.isValid && !composing.isCollapsed) {
      return super.buildTextSpan(context: context, style: style, withComposing: withComposing);
    }
    final spans = <InlineSpan>[];
    var inFence = false;
    final lines = text.split('\n');
    for (var i = 0; i < lines.length; i++) {
      final l = lines[i];
      final nl = i < lines.length - 1 ? '\n' : '';
      if (l.startsWith('```')) {
        inFence = !inFence;
        spans.add(TextSpan(text: '$l$nl', style: base.copyWith(color: _dim, fontFamily: 'Menlo')));
      } else if (inFence) {
        spans.add(TextSpan(text: '$l$nl', style: base.copyWith(color: _code, fontFamily: 'Menlo', backgroundColor: _codeBg)));
      } else if (l.startsWith('# ')) {
        spans.add(TextSpan(text: '$l$nl', style: base.copyWith(fontSize: 22, fontWeight: FontWeight.w700)));
      } else if (l.startsWith('## ')) {
        spans.add(TextSpan(text: '$l$nl', style: base.copyWith(fontSize: 17, fontWeight: FontWeight.w600)));
      } else if (l.startsWith('- [x] ')) {
        spans.add(TextSpan(text: '$l$nl', style: base.copyWith(color: _done, decoration: TextDecoration.lineThrough)));
      } else {
        var last = 0;
        for (final m in _inline.allMatches(l)) {
          if (m.start > last) spans.add(TextSpan(text: l.substring(last, m.start)));
          spans.add(TextSpan(
              text: m[0],
              style: m[1] != null ? base.copyWith(color: _link) : base.copyWith(color: _code, fontFamily: 'Menlo')));
          last = m.end;
        }
        spans.add(TextSpan(text: '${l.substring(last)}$nl'));
      }
    }
    return TextSpan(style: base, children: spans);
  }
}

class EditorSpikeApp extends StatefulWidget {
  const EditorSpikeApp({super.key});
  @override
  State<EditorSpikeApp> createState() => _EditorSpikeAppState();
}

class _EditorSpikeAppState extends State<EditorSpikeApp> {
  final original = sampleBody();
  late final controller = MarkdownController(text: original);
  final focus = FocusNode();
  final scroll = ScrollController();

  @override
  void initState() {
    super.initState();
    SchedulerBinding.instance.addPostFrameCallback((_) async {
      await SchedulerBinding.instance.endOfFrame;
      focus.requestFocus();
      if (Platform.environment['TKS_AUTOTYPE'] == '1') await autotype();
    });
  }

  Future<void> setValue(String text, int caret) async {
    controller.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: caret));
    await SchedulerBinding.instance.endOfFrame;
  }

  Future<void> autotype() async {
    final spansMatch =
        controller.buildTextSpan(context: context, style: const TextStyle(), withComposing: false).toPlainText() == original;
    final start = original.indexOf('Agents append', original.length ~/ 2);
    // Round trip first, on the untouched original: three characters in, three out (criterion 3).
    var at = start;
    await setValue(original, at);
    for (final ch in ['x', 'y', 'z']) {
      await setValue(controller.text.replaceRange(at, at, ch), at + 1);
      at++;
    }
    for (var i = 0; i < 3; i++) {
      await setValue(controller.text.replaceRange(at - 1, at, ''), at - 1);
      at--;
    }
    final a = utf8.encode(controller.text), b = utf8.encode(original);
    var roundTrip = a.length == b.length;
    for (var i = 0; roundTrip && i < a.length; i++) {
      roundTrip = a[i] == b[i];
    }
    // Then latency: 100 characters typed mid-document, each timed from the text change to its frame.
    final timings = <FrameTiming>[];
    void onTimings(List<FrameTiming> t) => timings.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(onTimings);
    const typed = 'the quick brown fox jumps over the lazy dog and keeps on typing until a hundred characters are in!';
    final perKey = <double>[];
    for (final ch in typed.split('')) {
      final sw = Stopwatch()..start();
      await setValue(controller.text.replaceRange(at, at, ch), at + 1);
      at++;
      perKey.add(sw.elapsedMicroseconds / 1000);
    }
    final afterTyping = controller.text == original.replaceRange(start, start, typed);
    SchedulerBinding.instance.removeTimingsCallback(onTimings);
    perKey.sort();
    double pct(List<double> xs, double p) => xs[((xs.length - 1) * p).round()];
    final build = timings.map((t) => t.buildDuration.inMicroseconds / 1000).toList()..sort();
    final raster = timings.map((t) => t.rasterDuration.inMicroseconds / 1000).toList()..sort();
    _report({
      'event': 'typing', 'lines': original.split('\n').length, 'chars': original.length, 'keystrokes': perKey.length,
      'keystroke_to_frame_ms': {'p50': pct(perKey, .5), 'p95': pct(perKey, .95), 'max': perKey.last},
      'build_ms': {'p50': pct(build, .5), 'p95': pct(build, .95), 'max': build.last},
      'raster_ms': {'p50': pct(raster, .5), 'p95': pct(raster, .95), 'max': raster.last},
      'spans_equal_text': spansMatch, 'text_after_typing_as_expected': afterTyping,
      'xyz_roundtrip_byte_identical': roundTrip,
      'refresh_hz': PlatformDispatcher.instance.views.first.display.refreshRate,
    });
    exit(0);
  }

  @override
  Widget build(BuildContext context) {
    return WidgetsApp(
      color: _link,
      debugShowCheckedModeBanner: false,
      builder: (context, _) => Container(
        color: _bg,
        padding: const EdgeInsets.all(24),
        child: EditableText(
          controller: controller,
          focusNode: focus,
          scrollController: scroll,
          maxLines: null,
          style: const TextStyle(color: _fg, fontSize: 14, height: 1.45, fontFamily: '.AppleSystemUIFont'),
          cursorColor: _link,
          backgroundCursorColor: _dim,
          selectionColor: const Color(0x555E6AD2),
          keyboardType: TextInputType.multiline,
        ),
      ),
    );
  }
}

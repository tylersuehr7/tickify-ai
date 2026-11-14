import 'package:flutter/widgets.dart';

import '../text_diff.dart';
import '../theme.dart';

/// What changed between two texts: lines added in green, removed in red, long unchanged stretches folded to a count,
/// under a [summary] of the counts. The History panel and Compare (a document's versions) show it.
class DiffView extends StatelessWidget {
  /// Creates the view.
  const DiffView({super.key, required this.lines, required this.summary});

  /// The comparison ([diffLines]).
  final List<DiffLine> lines;

  /// The line over it, from how many lines were added and removed.
  final String Function(int added, int removed) summary;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final added = lines.where((l) => l.op == DiffOp.added).length;
    final removed = lines.where((l) => l.op == DiffOp.removed).length;
    final rows = <Widget>[];
    var k = 0;
    while (k < lines.length) {
      if (lines[k].op != DiffOp.same) {
        rows.add(_line(t, lines[k]));
        k++;
        continue;
      }
      var end = k;
      while (end < lines.length && lines[end].op == DiffOp.same) {
        end++;
      }
      // Keep two lines of context on each side of a change; fold the rest.
      final run = end - k, keepBefore = k == 0 ? 0 : 2, keepAfter = end == lines.length ? 0 : 2;
      if (run > keepBefore + keepAfter + 1) {
        for (var i = k; i < k + keepBefore; i++) {
          rows.add(_line(t, lines[i]));
        }
        rows.add(
          Padding(
            padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
            child: Text(
              '… ${run - keepBefore - keepAfter} unchanged lines',
              style: t.small.copyWith(color: t.textFaint),
            ),
          ),
        );
        for (var i = end - keepAfter; i < end; i++) {
          rows.add(_line(t, lines[i]));
        }
      } else {
        for (var i = k; i < end; i++) {
          rows.add(_line(t, lines[i]));
        }
      }
      k = end;
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          summary(added, removed),
          key: const ValueKey('diff-summary'),
          style: t.small.copyWith(color: t.textDim),
        ),
        const SizedBox(height: ThemeTokens.s3),
        Expanded(child: ListView(children: rows)),
      ],
    );
  }

  Widget _line(ThemeTokens t, DiffLine l) {
    final (color, mark) = switch (l.op) {
      DiffOp.added => (t.success, '+'),
      DiffOp.removed => (t.danger, '−'),
      DiffOp.same => (null, ' '),
    };
    return Container(
      color: color?.withValues(alpha: .1),
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s2, vertical: 1),
      child: Text('$mark ${l.text}', style: t.mono.copyWith(fontSize: 12, height: 1.38, color: color ?? t.textDim)),
    );
  }
}

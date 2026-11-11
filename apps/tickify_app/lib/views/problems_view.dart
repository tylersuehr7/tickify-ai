import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/controller.dart';
import '../state/nav.dart';

/// The Problems view (PRD LT-1): lint results grouped by file, worst file first, each with severity, line, rule and
/// message. Fix buttons are shown for fixable problems but stay disabled until editing lands (M5).
class ProblemsView extends StatelessWidget {
  /// Creates the view.
  const ProblemsView({super.key, required this.controller, required this.nav});

  /// App state.
  final WorkspaceController controller;

  /// Navigation (a file header opens the note).
  final Nav nav;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final ws = controller.workspace;
      final problems = controller.problems;
      if (ws == null) return const SizedBox.shrink();
      final byFile = <String, List<Problem>>{};
      for (final p in problems ?? const <Problem>[]) {
        (byFile[p.path] ??= []).add(p);
      }
      int worst(List<Problem> ps) => ps.map((p) => p.severity.index).reduce((a, b) => a < b ? a : b);
      final files = byFile.keys.toList()
        ..sort((a, b) {
          final w = worst(byFile[a]!).compareTo(worst(byFile[b]!));
          return w != 0 ? w : a.compareTo(b);
        });
      final rows = <Widget>[];
      for (final f in files) {
        final ps = byFile[f]!..sort((a, b) => (a.line ?? -1).compareTo(b.line ?? -1));
        rows.add(
          _FileHeader(
            path: f,
            count: ps.length,
            onOpen: ws.notes.containsKey(f) ? () => nav.go(targetForPath(ws, f)) : null,
          ),
        );
        for (final p in ps) {
          rows.add(_ProblemRow(p, onFix: ws.info.writable && p.fix != null ? () => controller.apply(p.fix!) : null));
        }
      }
      final count = {for (final s in Severity.values) s: problems?.where((p) => p.severity == s).length ?? 0};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(
              TickityThemeTokens.s6,
              TickityThemeTokens.s5,
              TickityThemeTokens.s6,
              TickityThemeTokens.s3,
            ),
            child: Row(
              children: [
                const TText('Problems', kind: TextKind.title),
                const SizedBox(width: TickityThemeTokens.s4),
                if (problems != null)
                  TText(
                    '${count[Severity.error]} errors · ${count[Severity.warning]} warnings · ${count[Severity.info]} info'
                    ' in ${files.length} files',
                    kind: TextKind.small,
                  ),
              ],
            ),
          ),
          const TDivider(),
          Expanded(
            child: problems == null
                ? const Center(child: TText('Linting…', kind: TextKind.dim))
                : problems.isEmpty
                ? const Center(child: TText('No problems', kind: TextKind.dim))
                : ListView(
                    key: const ValueKey('problems'),
                    padding: const EdgeInsets.only(bottom: TickityThemeTokens.s6),
                    children: rows,
                  ),
          ),
        ],
      );
    },
  );
}

class _FileHeader extends StatelessWidget {
  const _FileHeader({required this.path, required this.count, this.onOpen});
  final String path;
  final int count;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return GestureDetector(
      key: ValueKey('problems-file-$path'),
      onTap: onOpen,
      child: Container(
        color: t.surface,
        padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s6, vertical: TickityThemeTokens.s3),
        margin: const EdgeInsets.only(top: TickityThemeTokens.s3),
        child: Row(
          children: [
            Flexible(child: TText(path, kind: TextKind.mono)),
            const SizedBox(width: TickityThemeTokens.s3),
            TText('$count', kind: TextKind.small),
          ],
        ),
      ),
    );
  }
}

class _ProblemRow extends StatelessWidget {
  const _ProblemRow(this.p, {this.onFix});
  final Problem p;
  final VoidCallback? onFix;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final (glyph, color) = switch (p.severity) {
      Severity.error => ('●', t.danger),
      Severity.warning => ('▲', t.warning),
      Severity.info => ('ℹ', t.info),
    };
    return Padding(
      key: ValueKey('problem-${p.path}-${p.code}-${p.line}'),
      padding: const EdgeInsets.fromLTRB(
        TickityThemeTokens.s6,
        TickityThemeTokens.s2,
        TickityThemeTokens.s6,
        TickityThemeTokens.s2,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 18, child: TText(glyph, color: color)),
          SizedBox(width: 48, child: TText(p.line == null ? '' : 'L${p.line! + 1}', kind: TextKind.small)),
          TChip(p.code, color: color),
          const SizedBox(width: TickityThemeTokens.s3),
          Expanded(child: TText(p.message, maxLines: null)),
          if (p.fix != null) ...[
            const SizedBox(width: TickityThemeTokens.s3),
            TButton('Fix', kind: ButtonKind.secondary, onPressed: onFix),
          ],
        ],
      ),
    );
  }
}

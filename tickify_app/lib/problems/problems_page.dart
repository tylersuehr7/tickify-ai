import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import '../shell/navigation_rules.dart';
import 'all_clear.dart';

/// The Problems view (PRD LT-1): lint results grouped by file, worst file first, each with severity, line, rule and
/// message. Fix buttons are shown for fixable problems but stay disabled until editing lands (M5).
class ProblemsView extends StatelessWidget {
  /// Creates the view.
  const ProblemsView({super.key, required this.repository, required this.nav});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation (a file header opens the note).
  final Nav nav;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: repository,
    builder: (context, _) {
      final ws = repository.workspace;
      final problems = repository.problems;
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
          rows.add(_ProblemRow(p, onFix: ws.info.writable && p.fix != null ? () => repository.apply(p.fix!) : null));
        }
      }
      final count = {for (final s in Severity.values) s: problems?.where((p) => p.severity == s).length ?? 0};
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s5, ThemeTokens.s6, ThemeTokens.s3),
            child: Row(
              children: [
                const TText('Problems', kind: TextKind.title),
                const SizedBox(width: ThemeTokens.s4),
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
                ? AllClear(files: ws.notes.length)
                : ListView(
                    key: const ValueKey('problems'),
                    padding: const EdgeInsets.only(bottom: ThemeTokens.s6),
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
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s3),
        margin: const EdgeInsets.only(top: ThemeTokens.s3),
        child: Row(
          children: [
            Flexible(child: TText(path, kind: TextKind.mono)),
            const SizedBox(width: ThemeTokens.s3),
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
      padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s2, ThemeTokens.s6, ThemeTokens.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 18, child: TText(glyph, color: color)),
          SizedBox(width: 48, child: TText(p.line == null ? '' : 'L${p.line! + 1}', kind: TextKind.small)),
          TChip(p.code, color: color),
          const SizedBox(width: ThemeTokens.s3),
          Expanded(child: TText(p.message, maxLines: null)),
          if (p.fix != null) ...[
            const SizedBox(width: ThemeTokens.s3),
            TButton('Fix', kind: ButtonKind.secondary, onPressed: onFix),
          ],
        ],
      ),
    );
  }
}

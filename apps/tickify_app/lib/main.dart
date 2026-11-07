import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/widgets.dart';

import 'state/controller.dart';
import 'ui/tokens.dart';
import 'ui/widgets.dart';

/// Env: `TICKIFY_OPEN=<folder>` opens it; `TICKIFY_BENCH=1` prints the load timings as JSON and exits.
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final env = Platform.environment;
  final controller = WorkspaceController();
  final folder = env['TICKIFY_OPEN'] ?? controller.lastRoot();
  if (env['TICKIFY_BENCH'] == '1' && folder != null) {
    final sw = Stopwatch()..start();
    await controller.open(folder);
    final total = sw.elapsedMicroseconds / 1000;
    final s = controller.lastLoad!;
    stdout.writeln(
      'TKS ${jsonEncode({'open_ms': total, 'load_ms': s.ms, 'parsed': s.parsed, 'cached': s.cached, 'files': s.files, 'issues': controller.workspace?.issues.length, 'rss_mb': ProcessInfo.currentRss / 1048576})}',
    );
    exit(0);
  }
  runApp(TickifyApp(home: Home(controller: controller)));
  if (folder != null) await controller.open(folder);
}

/// The M4 home until the shell lands (TAI-043): open a workspace and see what loaded.
class Home extends StatelessWidget {
  /// Creates the home.
  const Home({super.key, required this.controller});

  /// The app state.
  final WorkspaceController controller;

  Future<void> _pick() async {
    final dir = await getDirectoryPath(confirmButtonText: 'Open workspace');
    if (dir != null) await controller.open(dir);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final ws = controller.workspace;
        return Padding(
          padding: const EdgeInsets.all(Tokens.s6),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const TText('TickifyAI', kind: TextKind.title),
                  const SizedBox(width: Tokens.s5),
                  TButton('Open workspace…', kind: ButtonKind.primary, onPressed: controller.loading ? null : _pick),
                ],
              ),
              const SizedBox(height: Tokens.s5),
              if (controller.loading) const TText('Loading…', kind: TextKind.dim),
              if (controller.error != null)
                TText('Could not open: ${controller.error}', color: TickifyTheme.of(context).danger),
              if (ws != null) ...[
                TText(ws.info.title ?? controller.root!, kind: TextKind.heading),
                TText(controller.root!, kind: TextKind.mono),
                const SizedBox(height: Tokens.s3),
                TText(
                  '${ws.teams.length} teams · ${ws.projects.length} projects · ${ws.issues.length} issues'
                  '${ws.info.writable ? '' : ' · read-only: ${ws.info.notWritableReason}'}',
                  kind: TextKind.dim,
                ),
                TText('loaded in ${controller.lastLoad}', kind: TextKind.small),
              ],
            ],
          ),
        );
      },
    );
  }
}

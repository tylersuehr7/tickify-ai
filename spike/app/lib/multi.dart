// TAI-014: a second window showing one issue, its status kept in sync with the main window.
// Each window is its own Flutter engine (desktop_multi_window 0.3.1); they talk over a WindowMethodChannel.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:desktop_multi_window/desktop_multi_window.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const _channel = WindowMethodChannel('tks_issue_sync');
const _statuses = ['Todo', 'In Progress', 'In Review', 'Done'];
void _report(Map<String, Object?> m) => stdout.writeln('TKS ${jsonEncode(m)}');

Future<void> runMulti() async {
  final self = await WindowController.fromCurrentEngine();
  runApp(self.arguments == 'issue' ? const IssueWindow() : const MainWindow());
}

Widget _frame(String title, String status, Color c) => WidgetsApp(
      color: c,
      debugShowCheckedModeBanner: false,
      builder: (_, _) => Container(
        color: const Color(0xFF16171B),
        alignment: Alignment.center,
        child: Text('$title\nstatus: $status',
            textAlign: TextAlign.center, style: TextStyle(color: c, fontSize: 18, decoration: TextDecoration.none)),
      ),
    );

class MainWindow extends StatefulWidget {
  const MainWindow({super.key});
  @override
  State<MainWindow> createState() => _MainWindowState();
}

class _MainWindowState extends State<MainWindow> {
  String status = _statuses.first;
  final subReady = Completer<void>();

  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'ready') subReady.complete();
      if (call.method == 'status') setState(() => status = call.arguments as String);
      return null;
    });
    SchedulerBinding.instance.addPostFrameCallback((_) => run());
  }

  Future<void> run() async {
    final rssBefore = ProcessInfo.currentRss / 1048576;
    final sw = Stopwatch()..start();
    final sub = await WindowController.create(const WindowConfiguration(arguments: 'issue', hiddenAtLaunch: false));
    await subReady.future.timeout(const Duration(seconds: 10));
    final openMs = sw.elapsedMicroseconds / 1000;
    // Main → sub: change status, wait for the sub window to render it (its handler returns after its frame).
    final rtts = <double>[];
    for (var i = 0; i < 20; i++) {
      final next = _statuses[(i + 1) % _statuses.length];
      setState(() => status = next);
      final t = Stopwatch()..start();
      final shown = await _channel.invokeMethod<String>('status', next);
      rtts.add(t.elapsedMicroseconds / 1000);
      if (shown != next) throw StateError('sub shows $shown, expected $next');
    }
    // Sub → main: ask the sub window to change status itself and push it back.
    await _channel.invokeMethod<String>('bump');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final backSynced = status == 'In Progress';
    await Future<void>.delayed(const Duration(seconds: 2));
    rtts.sort();
    _report({
      'event': 'multiwindow', 'window_id': sub.windowId, 'open_to_ready_ms': openMs,
      'sync_rtt_ms': {'p50': rtts[rtts.length ~/ 2], 'max': rtts.last},
      'sub_to_main_synced': backSynced,
      'rss_one_window_mb': rssBefore, 'rss_two_windows_mb': ProcessInfo.currentRss / 1048576,
    });
    exit(0);
  }

  @override
  Widget build(BuildContext context) => _frame('Main window · TAI-008', status, const Color(0xFF8B95F0));
}

class IssueWindow extends StatefulWidget {
  const IssueWindow({super.key});
  @override
  State<IssueWindow> createState() => _IssueWindowState();
}

class _IssueWindowState extends State<IssueWindow> {
  String status = _statuses.first;
  @override
  void initState() {
    super.initState();
    _channel.setMethodCallHandler((call) async {
      switch (call.method) {
        case 'status':
          setState(() => status = call.arguments as String);
          await SchedulerBinding.instance.endOfFrame;
          return status;
        case 'bump':
          setState(() => status = 'In Progress');
          await _channel.invokeMethod('status', status);
          return status;
      }
      return null;
    });
    SchedulerBinding.instance.addPostFrameCallback((_) => _channel.invokeMethod('ready'));
  }

  @override
  Widget build(BuildContext context) => _frame('Issue window · TAI-008', status, const Color(0xFF26B5CE));
}

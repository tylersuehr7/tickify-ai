import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:tickify_core/tickify_core.dart';

import '../common/dates.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';
import '../shell/nav.dart';
import 'agents_rules.dart';

part 'agents_rows.dart';

/// The Agents view: who is working on what right now, what is waiting on a person, claims that have gone quiet, and
/// what
/// agents have written in their Logs this week. Read from the issues themselves; it follows the files live (the
/// watcher) and keeps its clocks current.
class AgentsPage extends StatefulWidget {
  /// Creates the page.
  const AgentsPage({super.key, required this.repository, required this.nav});

  /// The workspace.
  final WorkspaceRepository repository;

  /// Navigation.
  final Nav nav;

  @override
  State<AgentsPage> createState() => _AgentsPageState();
}

class _AgentsPageState extends State<AgentsPage> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    // Claims age and expire with nothing written: redraw each half minute.
    _tick = Timer.periodic(const Duration(seconds: 30), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  void _open(Issue i) => widget.nav.go(IssueTarget(i.id));

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.repository,
    builder: (context, _) {
      final c = widget.repository;
      final ws = c.workspace;
      if (ws == null) return const SizedBox.shrink();
      final now = c.clock.now();
      final o = agentsOverview(ws, now);
      final writable = ws.info.writable;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PageHeader(
            title: 'Agents',
            subtitle: [
              '${o.working.length} working',
              if (o.waiting.isNotEmpty) '${o.waiting.length} waiting on Human',
              if (o.stalled.isNotEmpty) '${o.stalled.length} stalled',
            ].join(' · '),
            actions: [
              if (o.inReview > 0)
                TButton(
                  '${o.inReview} in review',
                  key: const ValueKey('agents-review'),
                  onPressed: () => widget.nav.go(const NeedsAttentionTarget()),
                ),
            ],
          ),
          const TDivider(),
          Expanded(
            child: o.isEmpty
                ? const EmptyScene(
                    key: ValueKey('agents-empty'),
                    kind: SceneKind.rest,
                    title: 'No agents at work',
                    message:
                        'When an agent claims an issue (tickify next --claim), it shows here while it works, with '
                        'what it writes in the Log.',
                  )
                : ListView(
                    key: const ValueKey('agents'),
                    padding: const EdgeInsets.fromLTRB(ThemeTokens.s6, ThemeTokens.s5, ThemeTokens.s6, ThemeTokens.s6),
                    children: [
                      Align(
                        alignment: Alignment.topCenter,
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 880),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              if (o.waiting.isNotEmpty)
                                _Section(
                                  id: 'waiting',
                                  title: 'Waiting on Human',
                                  count: o.waiting.length,
                                  color: TickifyTheme.of(context).warning,
                                  children: [
                                    for (final w in o.waiting) _WaitingRow(w, now: now, onOpen: () => _open(w.issue)),
                                  ],
                                ),
                              _Section(
                                id: 'working',
                                title: 'Working now',
                                count: o.working.length,
                                color: TickifyTheme.of(context).success,
                                children: [
                                  if (o.working.isEmpty)
                                    const _Quiet(
                                      'No live claims. Agents pick up ready work with tickify next --claim.',
                                    ),
                                  for (final w in o.working) _ClaimRow(w, now: now, onOpen: () => _open(w.issue)),
                                ],
                              ),
                              if (o.stalled.isNotEmpty)
                                _Section(
                                  id: 'stalled',
                                  title: 'Stalled',
                                  hint: 'Claims past their pod\'s time limit that nobody released',
                                  count: o.stalled.length,
                                  color: TickifyTheme.of(context).textFaint,
                                  children: [
                                    for (final s in o.stalled)
                                      _ClaimRow(
                                        s,
                                        now: now,
                                        onOpen: () => _open(s.issue),
                                        onRelease: writable ? () => c.apply(ReleaseIssue(s.issue.id)) : null,
                                      ),
                                  ],
                                ),
                              if (o.activity.isNotEmpty)
                                _Section(
                                  id: 'activity',
                                  title: 'Activity',
                                  hint: 'What agents wrote in their Logs this week',
                                  count: o.activity.length,
                                  children: [..._activity(o.activity, now)],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
        ],
      );
    },
  );

  /// The feed, a heading for each day.
  Iterable<Widget> _activity(List<AgentLogLine> lines, DateTime now) sync* {
    String? day;
    for (final a in lines) {
      if (a.entry.date != day) {
        day = a.entry.date;
        yield _DayHeading(relativeDate(DateTime.tryParse(day), now) ?? day);
      }
      yield _ActivityRow(a, onOpen: () => _open(a.issue));
    }
  }
}

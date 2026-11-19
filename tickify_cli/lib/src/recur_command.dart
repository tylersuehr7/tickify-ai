import 'package:tickify_core/tickify_core.dart';

import 'cli.dart';

/// `tickify recur`: makes the issues recurring templates are due to make (format/v1.md F-38), one per template; with
/// `--list`, shows every template's schedule and next day instead. Safe to run often (from cron, or each session):
/// a template that made its issue already has nothing due.
class RecurCommand extends TickifyCommand {
  /// Creates the command.
  RecurCommand() {
    argParser.addFlag('list', negatable: false, help: 'Show the recurring templates and when each comes next.');
  }

  @override
  final name = 'recur';
  @override
  final description = 'Make the issues recurring templates (<Team>/Templates/Recurring/) are due to make.';
  @override
  final invocation = 'tickify recur [--list]';

  @override
  Future<int> run() async {
    final c = await ctx();
    var ws = await c.load();
    final now = c.clock.now();
    final today = DateTime(now.year, now.month, now.day);
    if (argResults!['list'] as bool) {
      final rows = [
        for (final r in recurringIssues(ws))
          {
            'path': r.path,
            'team': r.teamKey,
            'title': r.title,
            'recurs': r.recurs,
            'schedule': r.cadence?.describe(),
            'project': r.project,
            'last_created': r.lastCreated == null ? null : isoDay(r.lastCreated!),
            'due': dueDay(r, today) == null ? null : isoDay(dueDay(r, today)!),
            'next': nextDay(r, today) == null ? null : isoDay(nextDay(r, today)!),
          },
      ];
      c.ok(
        rows,
        rows.isEmpty
            ? 'no recurring templates'
            : [
                for (final r in rows)
                  '${r['team']}  ${r['title']}  ·  ${r['schedule'] ?? 'unreadable: "${r['recurs']}"'}'
                      '${r['due'] != null
                          ? '  ·  due ${r['due']}'
                          : r['next'] != null
                          ? '  ·  next ${r['next']}'
                          : ''}',
              ].join('\n'),
      );
      return Exit.ok;
    }
    final due = dueRecurring(ws, today);
    final made = <Map<String, Object?>>[];
    for (final (:recurring, :day) in due) {
      final edit = CreateRecurringIssue(recurring.path, isoDay(day));
      if (c.dryRun) {
        final r = plan(ws, edit, c.actor, c.clock);
        if (r is Rejected) throw CliError.fromProblem(r.problem);
        final created = (r as Planned).plan.changes.whereType<Create>().first.path;
        made.add({'template': recurring.path, 'day': isoDay(day), 'path': created, 'dry_run': true});
        continue;
      }
      switch (await apply(c.fs, ws, edit, c.actor, clock: c.clock)) {
        case Applied(:final workspace, :final plan):
          final path = plan.changes.whereType<Create>().first.path;
          final id = workspace.notes[path]?.string('id');
          made.add({'template': recurring.path, 'day': isoDay(day), 'id': id, 'path': path});
          ws = workspace;
        case Rejected(problem: Problem(code: 'already-created')):
          ws = await c.load(); // another tool made it meanwhile
        case Rejected(:final problem):
          throw CliError.fromProblem(problem);
        case Conflict(:final path):
          throw CliError('CONFLICT', '$path changed meanwhile; run again', Exit.conflict, path: path);
      }
    }
    c.ok(
      made,
      made.isEmpty ? 'nothing due' : [for (final m in made) '${m['id'] ?? '(dry run)'}  ${m['path']}'].join('\n'),
    );
    return Exit.ok;
  }
}

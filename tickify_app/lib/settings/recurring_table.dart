// The Workflow section's recurring issues (format/v1.md F-38): one row per template with its schedule, where its issues
// go and when the next comes; Schedule, Where, Edit, Delete; a field to make one.
part of 'settings_page.dart';

/// Schedules offered in the Schedule picker (any other that reads can be typed).
const _scheduleSuggestions = [
  'daily',
  'weekdays',
  'weekly on Mon',
  'weekly on Fri',
  'every 2 weeks on Mon',
  'monthly on the 1st',
  'monthly on the last day',
];

class _Recurring extends StatelessWidget {
  const _Recurring({required this.vm, required this.team, required this.writable});
  final SettingsViewModel vm;
  final Team team;
  final bool writable;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final c = vm.repository;
    final ws = c.workspace!;
    final commands = ShellCommands.of(context);
    final now = c.clock.now();
    final today = DateTime(now.year, now.month, now.day);
    final all = recurringIssues(ws).where((r) => r.teamKey == team.key).toList();

    PickerSpec schedule(RecurringIssue r) => PickerSpec(
      title: 'Schedule · ${r.name}',
      placeholder: r.recurs.isEmpty ? 'weekly on Mon' : r.recurs,
      items: () => [
        for (final s in _scheduleSuggestions)
          PickerItem(s, parseCadence(s)!.describe(), checked: r.recurs.toLowerCase() == s),
      ],
      choose: (it) => c.apply(SetRecurring(r.path, 'recurs', it.id)),
      freeText: (text) {
        if (parseCadence(text) == null) return 'Not a schedule: try daily, weekdays, weekly on Mon, monthly on the 1st';
        c.apply(SetRecurring(r.path, 'recurs', text));
        return null;
      },
    );

    PickerSpec where(RecurringIssue r) => PickerSpec(
      title: 'New issues go to · ${r.name}',
      items: () => [
        PickerItem('', 'Triage', checked: r.project == null),
        for (final p
            in ws.projects.values.where((p) => p.teamKey == team.key).toList()..sort((a, b) => a.id.compareTo(b.id)))
          PickerItem(p.id, '${p.id} ${p.title}', checked: r.project == p.id),
      ],
      choose: (it) => c.apply(SetRecurring(r.path, 'project', it.id.isEmpty ? null : it.id)),
    );

    String detail(RecurringIssue r) {
      final cadence = r.cadence;
      if (cadence == null) return r.recurs.isEmpty ? 'No schedule' : 'Schedule doesn\'t read: "${r.recurs}"';
      final to = r.project == null ? 'Triage' : r.project!;
      final due = dueDay(r, today), next = nextDay(r, today);
      final when = due != null
          ? (due == today ? 'due today' : 'due since ${shortDate(due, now)}')
          : next == null
          ? ''
          : 'next ${shortDate(next, now)}';
      return [cadence.describe(), to, if (when.isNotEmpty) when].join(' · ');
    }

    return _Table(
      children: [
        for (final r in all)
          _Row(
            key: ValueKey('recurring-${r.path}'),
            leading: SizedBox.square(
              dimension: 16,
              child: CustomPaint(painter: _RepeatGlyph(r.cadence == null ? t.warning : t.textFaint)),
            ),
            title: Row(
              children: [
                Flexible(child: TText(r.title)),
                const SizedBox(width: ThemeTokens.s3),
                Flexible(
                  child: Text(
                    detail(r),
                    key: ValueKey('recurring-detail-${r.path}'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(color: r.cadence == null ? t.warning : t.textFaint),
                  ),
                ),
              ],
            ),
            alwaysShowActions: true,
            actionsWidth: 300,
            actions: [
              if (writable) ...[
                _IconText(
                  'Schedule',
                  key: ValueKey('recurring-schedule-${r.path}'),
                  onTap: () => commands?.pick(schedule(r)),
                ),
                _IconText('Where', key: ValueKey('recurring-where-${r.path}'), onTap: () => commands?.pick(where(r))),
              ],
              _IconText('Edit', key: ValueKey('recurring-edit-${r.path}'), onTap: () => vm.nav.go(DocTarget(r.path))),
              if (writable) ...[
                _IconText(
                  'Delete',
                  key: ValueKey('recurring-delete-${r.path}'),
                  danger: true,
                  onTap: () => vm.deleteTemplate(r.path),
                ),
              ],
            ],
          ),
        if (writable)
          _AddRow(
            key: const ValueKey('add-recurring'),
            placeholder: 'New recurring issue, e.g. Weekly review',
            onAdd: vm.addRecurring,
          ),
        if (!writable && all.isEmpty) const _Quiet('No recurring issues'),
      ],
    );
  }
}

/// Two arrows chasing each other round: something that comes back.
class _RepeatGlyph extends CustomPainter {
  _RepeatGlyph(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.3
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final r = Rect.fromCircle(center: Offset(w / 2, w / 2), radius: w * .32);
    canvas
      ..drawArc(r, -2.6, 2.4, false, stroke)
      ..drawArc(r, .54, 2.4, false, stroke)
      ..drawPath(
        Path()
          ..moveTo(w * .7, w * .14)
          ..lineTo(w * .78, w * .3)
          ..lineTo(w * .6, w * .32),
        stroke,
      )
      ..drawPath(
        Path()
          ..moveTo(w * .3, w * .86)
          ..lineTo(w * .22, w * .7)
          ..lineTo(w * .4, w * .68),
        stroke,
      );
  }

  @override
  bool shouldRepaint(_RepeatGlyph old) => old.color != color;
}

/// A quiet line in a table that has nothing.
class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.all(ThemeTokens.s3),
      child: Text(text, style: t.small.copyWith(color: t.textFaint)),
    );
  }
}

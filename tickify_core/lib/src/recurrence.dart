/// Recurring issues (format/v1.md F-38): a team's `Templates/Recurring/<Name>.md` makes a new issue on a schedule
/// written in plain words (`weekly on Mon`). Which are due, and when each comes next; the edit that makes one is
/// `CreateRecurringIssue`.
library;

import 'note.dart';
import 'workspace.dart';

/// Where a team's recurring templates are, under its folder.
const recurringFolder = 'Templates/Recurring';

const _days = ['mon', 'tue', 'wed', 'thu', 'fri', 'sat', 'sun'];
const _dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

/// A schedule (F-38): the days a recurring issue is made on.
sealed class Cadence {
  const Cadence();

  /// Whether [day] is one of its days, counting from [anchor] (the template's `starts`) for "every N".
  bool matches(DateTime day, DateTime anchor);

  /// How it reads, for showing (`Weekly on Monday`).
  String describe();
}

/// Every day, or every [n] days from the anchor.
final class EveryDays extends Cadence {
  /// Creates the cadence.
  const EveryDays(this.n);

  /// How many days apart.
  final int n;

  @override
  bool matches(DateTime day, DateTime anchor) {
    final d = _daysBetween(anchor, day);
    return d >= 0 && d % n == 0;
  }

  @override
  String describe() => n == 1 ? 'Daily' : 'Every $n days';
}

/// Monday to Friday.
final class Weekdays extends Cadence {
  /// Creates the cadence.
  const Weekdays();

  @override
  bool matches(DateTime day, DateTime anchor) => day.weekday <= DateTime.friday;

  @override
  String describe() => 'Weekdays';
}

/// On [weekdays] (1 Monday … 7 Sunday), every [n] weeks from the anchor's week.
final class EveryWeeks extends Cadence {
  /// Creates the cadence.
  const EveryWeeks(this.n, this.weekdays);

  /// How many weeks apart.
  final int n;

  /// The days, `DateTime.monday`…`DateTime.sunday`.
  final Set<int> weekdays;

  @override
  bool matches(DateTime day, DateTime anchor) {
    if (!weekdays.contains(day.weekday)) return false;
    final weeks = _daysBetween(_monday(anchor), _monday(day)) ~/ 7;
    return weeks >= 0 && weeks % n == 0;
  }

  @override
  String describe() {
    final days = [for (final d in weekdays.toList()..sort()) _dayNames[d - 1]].join(', ');
    return n == 1 ? 'Weekly on $days' : 'Every $n weeks on $days';
  }
}

/// On [day] of every [n]th month (0 for the last day; a day past a month's end falls on its last day).
final class EveryMonths extends Cadence {
  /// Creates the cadence.
  const EveryMonths(this.n, this.day);

  /// How many months apart.
  final int n;

  /// 1–31, or 0 for the last day.
  final int day;

  @override
  bool matches(DateTime d, DateTime anchor) {
    final months = (d.year - anchor.year) * 12 + d.month - anchor.month;
    if (months < 0 || months % n != 0) return false;
    final last = DateTime(d.year, d.month + 1, 0).day;
    return d.day == (day == 0 || day > last ? last : day);
  }

  @override
  String describe() {
    final on = day == 0 ? 'the last day' : 'the ${_ordinal(day)}';
    return n == 1 ? 'Monthly on $on' : 'Every $n months on $on';
  }
}

String _ordinal(int n) {
  if (n % 100 >= 11 && n % 100 <= 13) return '${n}th';
  return '$n${switch (n % 10) {
    1 => 'st',
    2 => 'nd',
    3 => 'rd',
    _ => 'th',
  }}';
}

int _daysBetween(DateTime a, DateTime b) =>
    DateTime.utc(b.year, b.month, b.day).difference(DateTime.utc(a.year, a.month, a.day)).inDays;

DateTime _monday(DateTime d) => DateTime(d.year, d.month, d.day - (d.weekday - 1));

int? _weekday(String s) {
  final k = s.trim().toLowerCase();
  if (k.length < 3) return null;
  final i = _days.indexOf(k.substring(0, 3));
  return i < 0 || !_dayNames[i].toLowerCase().startsWith(k) ? null : i + 1;
}

/// Reads a schedule (F-38), or null when it doesn't read:
/// `daily`, `weekdays`, `every <n> days`, `weekly on <day>[, <day>…]`, `every <n> weeks on <day>[, …]`,
/// `monthly on the <nth|last>`, `every <n> months on the <nth|last>`. Days are `Mon` or `Monday`; any letter case.
Cadence? parseCadence(String text) {
  final s = text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  if (s == 'daily' || s == 'every day') return const EveryDays(1);
  if (s == 'weekdays' || s == 'every weekday') return const Weekdays();
  RegExpMatch? m;
  if ((m = RegExp(r'^every (\d+) days$').firstMatch(s)) != null) {
    final n = int.parse(m![1]!);
    return n < 1 ? null : EveryDays(n);
  }
  if ((m = RegExp(r'^(?:weekly|every (\d+) weeks?) on (.+)$').firstMatch(s)) != null) {
    final n = m![1] == null ? 1 : int.parse(m[1]!);
    final days = <int>{};
    for (final part in m[2]!.split(RegExp(r',| and '))) {
      final d = _weekday(part);
      if (d == null) return null;
      days.add(d);
    }
    return n < 1 || days.isEmpty ? null : EveryWeeks(n, days);
  }
  if ((m = RegExp(r'^(?:monthly|every (\d+) months?) on the (last|(\d{1,2})(?:st|nd|rd|th)?)(?: day)?$')
          .firstMatch(s)) !=
      null) {
    final n = m![1] == null ? 1 : int.parse(m[1]!);
    final day = m[2] == 'last' ? 0 : int.parse(m[3]!);
    return n < 1 || day > 31 || (day == 0 && m[2] != 'last') ? null : EveryMonths(n, day);
  }
  return null;
}

/// A recurring template (F-38), as read from its note.
final class RecurringIssue {
  /// Creates one.
  const RecurringIssue({
    required this.note,
    required this.teamKey,
    required this.name,
    required this.recurs,
    required this.cadence,
    required this.project,
    required this.title,
    required this.starts,
    required this.lastCreated,
    required this.fields,
  });

  /// The template.
  final Note note;

  /// Its team.
  final String teamKey;

  /// Its file name, without `.md`.
  final String name;

  /// `recurs` as written.
  final String recurs;

  /// `recurs` read, or null when it doesn't read (lint says so; nothing is made).
  final Cadence? cadence;

  /// `project`: where its issues go, or null for the team's Triage.
  final String? project;

  /// `title`, else [name]: each issue is titled `<title> <YYYY-MM-DD>`.
  final String title;

  /// `starts` (else `created`): no issue is made for an earlier day, and "every N" counts from it.
  final DateTime? starts;

  /// `last_created`: the day of the last issue made.
  final DateTime? lastCreated;

  /// The new issue's properties: every other frontmatter key (`priority`, `labels`, …).
  final Map<String, Object?> fields;

  /// Workspace-relative path.
  String get path => note.path;
}

/// The keys a recurring template has for itself; the rest are the new issue's.
const recurringKeys = {'recurs', 'project', 'title', 'starts', 'last_created', 'created', 'updated', 'type', 'schema'};

DateTime? _date(Object? v) => v == null ? null : DateTime.tryParse('$v'.trim());

/// Every recurring template in [ws], by team then name.
List<RecurringIssue> recurringIssues(Workspace ws) {
  final out = <RecurringIssue>[];
  for (final team in ws.teams.values) {
    final prefix = '${team.folder}/$recurringFolder/';
    for (final n in ws.notes.values) {
      if (!n.path.startsWith(prefix) || !n.path.endsWith('.md') || n.path.substring(prefix.length).contains('/')) {
        continue;
      }
      final name = n.path.substring(prefix.length, n.path.length - 3);
      final recurs = n.string('recurs') ?? '';
      out.add(
        RecurringIssue(
          note: n,
          teamKey: team.key,
          name: name,
          recurs: recurs,
          cadence: parseCadence(recurs),
          project: n.string('project')?.trim().isEmpty ?? true ? null : n.string('project')!.trim(),
          title: n.string('title')?.trim().isNotEmpty ?? false ? n.string('title')!.trim() : name,
          starts: _date(n.fields['starts']?.value) ?? _date(n.fields['created']?.value),
          lastCreated: _date(n.fields['last_created']?.value),
          fields: {
            for (final f in n.fields.values)
              if (!recurringKeys.contains(f.key)) f.key: f.value,
          },
        ),
      );
    }
  }
  out.sort((a, b) {
    final t = a.teamKey.compareTo(b.teamKey);
    return t != 0 ? t : a.name.toLowerCase().compareTo(b.name.toLowerCase());
  });
  return out;
}

/// How far back a missed day is looked for (a template not run for longer makes one issue, for the latest day).
const _lookBack = 400;

/// The latest of [r]'s days that is due at [today] (on or before it, after `last_created`, not before `starts`), or
/// null. Missed days collapse into this one: one issue, never a backlog of them.
DateTime? dueDay(RecurringIssue r, DateTime today) {
  final c = r.cadence;
  if (c == null) return null;
  final anchor = r.starts ?? today;
  final t = DateTime(today.year, today.month, today.day);
  for (var k = 0; k <= _lookBack; k++) {
    final d = DateTime(t.year, t.month, t.day - k);
    if (r.lastCreated != null && !d.isAfter(r.lastCreated!)) return null;
    if (d.isBefore(DateTime(anchor.year, anchor.month, anchor.day))) return null;
    if (c.matches(d, anchor)) return d;
  }
  return null;
}

/// [r]'s next day after [today] (for showing), or null.
DateTime? nextDay(RecurringIssue r, DateTime today) {
  final c = r.cadence;
  if (c == null) return null;
  final anchor = r.starts ?? today;
  for (var k = 1; k <= _lookBack; k++) {
    final d = DateTime(today.year, today.month, today.day + k);
    if (!d.isBefore(DateTime(anchor.year, anchor.month, anchor.day)) && c.matches(d, anchor)) return d;
  }
  return null;
}

/// Every recurring template due at [today], with its day.
List<({RecurringIssue recurring, DateTime day})> dueRecurring(Workspace ws, DateTime today) => [
  for (final r in recurringIssues(ws))
    if (dueDay(r, today) case final d?) (recurring: r, day: d),
];

/// A day as `YYYY-MM-DD`.
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

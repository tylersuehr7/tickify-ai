const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// A date for lists: `Nov 10`, with the year when it isn't [now]'s (`Nov 10, 2025`). Null for null.
String? shortDate(DateTime? d, DateTime now) {
  if (d == null) return null;
  final md = '${_months[d.month - 1]} ${d.day}';
  return d.year == now.year ? md : '$md, ${d.year}';
}

/// How long ago, for recent dates (`Today`, `Yesterday`, `3 days ago`), else [shortDate].
String? relativeDate(DateTime? d, DateTime now) {
  if (d == null) return null;
  final days = DateTime(now.year, now.month, now.day).difference(DateTime(d.year, d.month, d.day)).inDays;
  return switch (days) {
    <= 0 => 'Today', // later than now: a clock a little ahead, so as good as now
    1 => 'Yesterday',
    > 1 && < 7 => '$days days ago',
    _ => shortDate(d, now),
  };
}

/// A `YYYY-MM-DD` (or ISO date-time) string as a date, or null.
DateTime? parseDate(String? s) {
  if (s == null) return null;
  // As written, on the wall clock of whoever wrote it: a date-time's offset is left off, so its day is the day it
  // says (not the day it was in UTC).
  final m = _written.firstMatch(s.trim());
  return DateTime.tryParse(m == null ? s.trim() : m[1]!);
}

final _written = RegExp(r'^(\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2})?)?)');

/// A `YYYY-MM-DD` date, the only date form the files use.
final isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

final _stamp = RegExp(r'^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2}))?');

/// A date or date-time from a file, in full: `Nov 19, 2026, 14:32` for a date-time (`2026-11-19T14:32:05-05:00`, or
/// a Log line's `2026-11-19 14:32`), `Nov 10, 2026` for a plain date. The time is the one written (no conversion
/// between time zones), and never made up: a date alone stays a date. [raw] itself when it is neither; null for null.
/// The one place the app spells a date with its time; pass [time] (`HH:MM`) when it is kept apart from the date.
String? dateTimeText(String? raw, {String? time}) {
  if (raw == null) return null;
  final text = raw.trim();
  final m = _stamp.firstMatch(time == null ? text : '$text $time');
  final month = m == null ? 0 : int.parse(m[2]!);
  if (m == null || month < 1 || month > 12) return text;
  final date = '${_months[month - 1]} ${int.parse(m[3]!)}, ${m[1]}';
  return m[4] == null ? date : '$date, ${m[4]}:${m[5]}';
}

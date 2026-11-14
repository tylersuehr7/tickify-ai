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
DateTime? parseDate(String? s) => s == null ? null : DateTime.tryParse(s.trim());

/// A `YYYY-MM-DD` date, the only date form the files use.
final isoDate = RegExp(r'^\d{4}-\d{2}-\d{2}$');

/// Rules about teams.
library;

/// A team key suggested from [name]: the initials of several words (`Payment Gateway` → `PG`), else the first three
/// letters (`Nebula` → `NEB`), made unique among [taken] with a trailing letter. Empty when [name] has too few letters.
String suggestTeamKey(String name, Set<String> taken) {
  final words = name.toUpperCase().split(RegExp(r'[^A-Z]+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  var key = words.length >= 2 ? words.take(4).map((w) => w[0]).join() : words.first;
  if (key.length > 3 && words.length < 2) key = key.substring(0, 3);
  if (key.length < 2) return '';
  var candidate = key;
  for (var k = 0; taken.contains(candidate) && k < 26; k++) {
    candidate = '${key.length >= 6 ? key.substring(0, 5) : key}${String.fromCharCode(65 + k)}';
  }
  return candidate;
}

/// Converting a format 1 workspace to format 2 (format/CHANGELOG.md, "Converting a version 1 workspace").
///
/// Self-contained on purpose: it reads version 1 by paths and frontmatter lines alone, not through the workspace
/// model, so it keeps working when the model only knows version 2.
library;

import 'agent_guide.dart';
import 'links.dart';
import 'sections.dart';

/// Why a workspace can't be converted as it is.
final class MigrationError implements Exception {
  /// Creates the error.
  const MigrationError(this.message);

  /// What to fix first.
  final String message;

  @override
  String toString() => message;
}

/// A conversion: where each file goes, the new text of each file that changes, and what a person should know.
final class Migration {
  /// Creates a conversion.
  const Migration(this.moves, this.texts, this.report);

  /// Old path → new path, for every file that moves (to `.trash/` included).
  final Map<String, String> moves;

  /// New path → new text, for every Markdown file whose text changes. The workspace README is among them; writing
  /// it last leaves an interrupted conversion a version 1 workspace.
  final Map<String, String> texts;

  /// Lines for the person: what went to the trash, what was renamed, what to look at.
  final List<String> report;

  /// [files] (path → text, version 1) after this conversion, with the files it adds.
  Map<String, String> applyTo(Map<String, String> files) => {
    for (final e in files.entries) moves[e.key] ?? e.key: texts[moves[e.key] ?? e.key] ?? e.value,
    for (final e in texts.entries)
      if (!files.containsKey(e.key) && !moves.containsValue(e.key)) e.key: e.value,
  };
}

final _podId = RegExp(r'^[A-Z]{2,6}$');
final _why = RegExp(r'^## Why(\r?)$', multiLine: true);
final _projectFolder = RegExp(r'^(P-[A-Z]{2,6}-\d{3,})(?: (.*))?$');
final _issueFile = RegExp(r'^([A-Z]{2,6}-\d{3,})(?: .*)?\.md$');
final _milestoneFile = RegExp(r'^M(\d+)(?: .*)?\.md$');
final _fmKey = RegExp(r'^([A-Za-z_][\w-]*):(.*)$');
const _required = ['Triage', 'Done', 'Canceled'];

/// What a version 1 file is, by its path.
sealed class _Kind {
  const _Kind();
}

final class _Issue extends _Kind {
  const _Issue(this.id, this.triage);
  final String id;
  final bool triage;
}

final class _Milestone extends _Kind {
  const _Milestone(this.project, this.n);
  final String project;
  final String n;
}

final class _ProjectReadme extends _Kind {
  const _ProjectReadme(this.project);
  final String project;
}

final class _PodReadme extends _Kind {
  const _PodReadme(this.pod);
  final String pod;
}

final class _Board extends _Kind {
  const _Board(this.project);
  final String project;
}

final class _Doc extends _Kind {
  const _Doc();
}

final class _Media extends _Kind {
  const _Media();
}

final class _Template extends _Kind {
  const _Template();
}

final class _Trash extends _Kind {
  const _Trash();
}

/// The conversion of a version 1 workspace: [notes] is every Markdown file (path → text) and [others] every other
/// file's path, both without the paths version 1 ignores (names starting with `.`). [now] names what goes to the
/// trash. [ignored] are the paths version 1 ignores: those inside a team's folder move with it. Throws [MigrationError] when the workspace isn't version 1 or something has no single answer.
Migration migrateV1ToV2(
  Map<String, String> notes,
  Iterable<String> others, {
  required DateTime now,
  Iterable<String> ignored = const [],
}) {
  final root = _Front.of(notes['README.md'] ?? '');
  if (root.string('type') != 'workspace') throw const MigrationError('this folder has no workspace README.md');
  if (root.string('format') != '1') {
    throw MigrationError('this workspace is format ${root.string('format') ?? '?'}, not 1');
  }
  final report = <String>[];
  final stamp =
      '${now.year}-${_two(now.month)}-${_two(now.day)} ${_two(now.hour)}${_two(now.minute)}${_two(now.second)}';

  // Pods: top-level folders whose README says `type: team`.
  final podOf = <String, String>{}; // folder → ID
  final hadTriage = <String>{}; // pods whose statuses had Triage
  final members = <String>{}; // every team's: people, who are all `Human` in version 2
  for (final e in notes.entries) {
    final parts = e.key.split('/');
    if (parts.length != 2 || parts[1] != 'README.md') continue;
    final f = _Front.of(e.value);
    if (f.string('type') != 'team') continue;
    final key = f.string('key') ?? '';
    if (!_podId.hasMatch(key)) throw MigrationError('${e.key}: key "$key" is not 2–6 capital letters');
    if (podOf.containsValue(key)) throw MigrationError('two teams have the key $key');
    podOf[parts[0]] = key;
    if (f.list('statuses').contains('Triage')) hadTriage.add(key);
    members.addAll(f.list('members'));
  }

  final moves = <String, String>{};
  final kinds = <String, _Kind>{};
  final taken = <String>{}; // new paths, lower-cased
  final projectPod = <String, String>{}; // project ID → pod ID
  final milestones = <String, Set<String>>{}; // project ID → {n}
  String unique(String path) {
    if (taken.add(path.toLowerCase())) return path;
    final dot = path.lastIndexOf('.'), slash = path.lastIndexOf('/');
    final stem = dot > slash ? path.substring(0, dot) : path, ext = dot > slash ? path.substring(dot) : '';
    for (var k = 2; ; k++) {
      final next = '$stem $k$ext';
      if (taken.add(next.toLowerCase())) return next;
    }
  }

  String trash(String owner, String path) => unique('.trash/$stamp $owner ${path.split('/').last}');
  void put(String from, String to, _Kind kind) {
    kinds[from] = kind;
    if (to != from) moves[from] = to;
  }

  // Templates: gathered, then merged below.
  final issueTemplates = <String>[], projectTemplates = <String>[];

  String library(String base, List<String> rest) => unique('$base/Library/${rest.join('/')}');
  void place(String path, {required bool md}) {
    final parts = path.split('/');
    if (parts.first == '_Library') {
      md
          ? put(path, unique('Library/${parts.skip(1).join('/')}'), const _Doc())
          : put(path, unique('Media/${parts.last}'), const _Media());
      return;
    }
    final pod = podOf[parts.first];
    if (pod == null || parts.length < 2) {
      taken.add(path.toLowerCase()); // not TickifyAI's: stays where it is
      return;
    }
    final base = 'Pods/$pod';
    final inProject = parts.length > 3 && parts[1] == 'Projects' ? _projectFolder.firstMatch(parts[2]) : null;
    if (inProject != null) {
      final id = inProject[1]!, pbase = '$base/Projects/$id', rest = parts.sublist(3);
      projectPod[id] = pod;
      if (!md) {
        parts.last == 'Board.base' && rest.length == 1
            ? put(path, trash(id, path), _Board(id))
            : put(path, unique('Media/${parts.last}'), const _Media());
      } else if (rest.length == 1 && rest[0] == 'README.md') {
        put(path, '$pbase/README.md', _ProjectReadme(id));
      } else if (rest[0] == 'Templates') {
        kinds[path] = const _Template();
        rest.length == 2 && rest[1] == 'Issue.md'
            ? issueTemplates.add(path)
            : put(path, trash(id, path), const _Trash());
      } else if (rest.length == 2 && rest[0] == 'Milestones' && _milestoneFile.hasMatch(rest[1])) {
        final n = _milestoneFile.firstMatch(rest[1])![1]!;
        (milestones[id] ??= {}).add(n);
        put(path, unique('$pbase/Milestones/$id-M$n.md'), _Milestone(id, n));
      } else if (rest.length == 2 && rest[0] == 'Issues' && _issueFile.hasMatch(rest[1])) {
        final issue = _issueFile.firstMatch(rest[1])![1]!;
        put(path, unique('$pbase/Issues/$issue.md'), _Issue(issue, false));
      } else {
        put(
          path,
          library(pbase, rest[0] == '_Library' || rest[0] == 'Resources' ? rest.sublist(1) : rest),
          const _Doc(),
        );
      }
      return;
    }
    final rest = parts.sublist(1);
    if (!md) {
      put(path, unique('Media/${parts.last}'), const _Media());
    } else if (rest.length == 1 && rest[0] == 'README.md') {
      put(path, '$base/README.md', _PodReadme(pod));
    } else if (rest[0] == 'Templates') {
      kinds[path] = const _Template();
      if (rest.length == 2 && rest[1] == 'Issue.md') {
        issueTemplates.add(path);
      } else if (rest.length == 2 && rest[1] == 'Project.md') {
        projectTemplates.add(path);
      } else if (rest.length == 3 && rest[1] == 'Documents') {
        final to = '.templates/Documents/${rest[2]}';
        put(
          path,
          taken.contains(to.toLowerCase())
              ? unique('.templates/Documents/${rest[2].substring(0, rest[2].length - 3)} ($pod).md')
              : unique(to),
          const _Template(),
        );
      } else {
        put(path, trash(pod, path), const _Trash());
      }
    } else if (rest.length == 2 && rest[0] == 'Triage' && _issueFile.hasMatch(rest[1])) {
      final issue = _issueFile.firstMatch(rest[1])![1]!;
      put(path, unique('$base/Issues/$issue.md'), _Issue(issue, true));
    } else {
      put(path, library(base, rest[0] == '_Library' || rest[0] == 'Resources' ? rest.sublist(1) : rest), const _Doc());
    }
  }

  // Libraries first, so a document in Resources/ of the same name is the one that gets a number.
  final md = notes.keys.toList()
    ..sort((a, b) {
      final x = a.contains('/Resources/') ? 1 : 0, y = b.contains('/Resources/') ? 1 : 0;
      return x != y ? x - y : a.compareTo(b);
    });
  for (final path in md) {
    place(path, md: true);
  }
  for (final path in others.toList()..sort()) {
    place(path, md: false);
  }
  // What version 1 ignores inside a team's folder (leftover temp files, dot folders) goes where the folder went.
  for (final path in ignored.toList()..sort()) {
    final parts = path.split('/');
    final pod = podOf[parts.first];
    if (pod == null || parts.length < 2) continue;
    final rest = parts.sublist(1);
    if (rest.length > 2 && rest[0] == 'Projects' && _projectFolder.hasMatch(rest[1])) {
      rest[1] = _projectFolder.firstMatch(rest[1])![1]!;
      if (rest[2] == '_Library') rest[2] = 'Library';
    } else if (rest[0] == 'Triage') {
      rest[0] = 'Issues';
    } else if (rest[0] == '_Library') {
      rest[0] = 'Library';
    }
    moves[path] = unique('Pods/$pod/${rest.join('/')}');
  }

  // One issue template and one project template (the first pod's, by ID); the rest go to the trash.
  String owner(String path) {
    final parts = path.split('/');
    return parts.length > 3 && parts[1] == 'Projects' ? _projectFolder.firstMatch(parts[2])![1]! : podOf[parts[0]]!;
  }

  int byOwner(String a, String b) {
    final pa = podOf[a.split('/').first]!, pb = podOf[b.split('/').first]!;
    if (pa != pb) return pa.compareTo(pb);
    final ta = a.split('/')[1] == 'Templates' ? 0 : 1, tb = b.split('/')[1] == 'Templates' ? 0 : 1; // the pod's first
    return ta != tb ? ta - tb : a.compareTo(b);
  }

  final texts = <String, String>{};
  issueTemplates.sort(byOwner);
  projectTemplates.sort(byOwner);
  if (issueTemplates.isNotEmpty) {
    final base = issueTemplates.first;
    var merged = _Front.of(notes[base]!);
    for (final other in issueTemplates.skip(1)) {
      merged = merged.mergedWith(_Front.of(notes[other]!), base, other);
      put(other, trash(owner(other), other), const _Template());
      report.add('Issue template of ${owner(other)} merged into .templates/Issue.md; the file is in the trash');
    }
    put(base, '.templates/Issue.md', const _Template());
    texts['.templates/Issue.md'] = merged.text;
    if (issueTemplates.length > 1) report.add('.templates/Issue.md starts from ${owner(base)}\'s template');
  }
  for (final (k, path) in projectTemplates.indexed) {
    if (k == 0) {
      put(path, '.templates/Project.md', const _Template());
    } else {
      put(path, trash(owner(path), path), const _Template());
      report.add(
        'Project template of ${owner(path)} is in the trash: .templates/Project.md is ${owner(projectTemplates.first)}\'s',
      );
    }
  }
  for (final e in moves.entries) {
    if (e.value.startsWith('.trash/') && kinds[e.key] is! _Template) report.add('${e.key} moved to the trash');
    if (kinds[e.key] is _Media && e.value.split('/').last != e.key.split('/').last) {
      report.add('${e.key} renamed ${e.value.split('/').last} (the name was taken in Media/)');
    }
    if (kinds[e.key] is _Doc && e.value.split('/').last != e.key.split('/').last) {
      report.add('${e.key} renamed ${e.value.split('/').last} (the name was taken in its Library)');
    }
  }

  // Links, resolved as version 1 resolved them, written the version 2 way.
  final aliases = <String, List<String>>{};
  for (final e in notes.entries) {
    final a = _Front.of(e.value).list('aliases');
    if (a.isNotEmpty) aliases[e.key] = a;
  }
  final resolver = LinkResolver([...notes.keys, ...others], aliases);
  final issuePath = <String, String>{
    for (final e in kinds.entries)
      if (e.value case _Issue(:final id)) id: e.key,
  };
  String stem(String path) => path.endsWith('.md') ? path.substring(0, path.length - 3) : path;
  final newNames = <String, int>{};
  for (final path in notes.keys) {
    final name = stem(moves[path] ?? path).split('/').last;
    newNames[name] = (newNames[name] ?? 0) + 1;
  }

  String? relink(WikiLink l) {
    final from = switch (resolver.resolve(l.target)) {
      Resolved(:final path) => path,
      _ => issuePath[l.target.split(' ').first], // F-15: an issue link that only its ID still finds
    };
    if (from == null) return null;
    final kind = kinds[from], to = moves[from] ?? from;
    final oldName = stem(from).split('/').last;
    var target = l.target, alias = l.alias, heading = l.heading, block = l.block;
    switch (kind) {
      case _Issue(:final id):
        target = id;
        if (alias == oldName || alias == id) alias = null;
      case _Milestone(:final project, :final n):
        target = '$project-M$n';
        if (alias == oldName) alias = 'M$n';
      case _Board(:final project):
        if (heading != null && (milestones[project]?.contains(heading.replaceFirst('M', '')) ?? false)) {
          target = '$project-$heading';
          alias = null;
        } else {
          target = 'Pods/${projectPod[project]}/Projects/$project/README';
          alias = project;
        }
        heading = null;
      case _ProjectReadme(:final project):
        target = stem(to);
        if (alias == null || alias == from.split('/')[2]) alias = project;
      case _PodReadme(:final pod):
        target = stem(to);
        alias ??= pod;
      case _Media():
        target = to.split('/').last;
      case _Doc():
        final name = stem(to).split('/').last;
        target = l.target.contains('/') || newNames[name] != 1 ? stem(to) : name;
        if (target.contains('/') && alias == null && !l.target.contains('/')) alias = name;
      case _Template() || _Trash() || null:
        return null;
    }
    final bar = l.raw.contains(r'\|') ? r'\|' : '|';
    return '${l.embed ? '!' : ''}[[$target${heading == null ? '' : '#$heading'}${block == null ? '' : '#^$block'}'
        '${alias == null ? '' : '$bar$alias'}]]';
  }

  for (final e in notes.entries) {
    final kind = kinds[e.key];
    final to = moves[e.key] ?? e.key;
    if (to.startsWith('.trash/')) continue;
    var text = texts[to] ?? e.value;
    if (kind is _Template) {
      text = text.replaceAll('{{team}}', '{{pod}}').replaceAllMapped(_why, (m) => '## Description${m[1]}');
    } else {
      final lines = text.split('\n');
      for (final (i, l) in linksWithLines(text)) {
        final next = relink(l);
        if (next != null && next != l.raw) lines[i] = lines[i].replaceAll(l.raw, next);
      }
      text = lines.join('\n');
    }
    switch (kind) {
      case _PodReadme():
        final f = _Front.of(text);
        final statuses = f.list('statuses');
        final missing = [
          for (final s in _required)
            if (!statuses.contains(s)) s,
        ];
        if (missing.isNotEmpty) {
          report.add('$to: added the ${missing.join(', ')} status${missing.length == 1 ? '' : 'es'}');
        }
        text = f.set('type', 'pod').renamed('key', 'id').set('format', '2').removed('milestone_statuses').withStatuses([
          if (!statuses.contains('Triage')) 'Triage',
          ...statuses,
          for (final s in _required.skip(1))
            if (!statuses.contains(s)) s,
        ], changed: missing.isNotEmpty).text;
      case _ProjectReadme():
        text = _Front.of(text).renamed('team', 'pod').text;
      case _Milestone(:final project, :final n):
        final f = _Front.of(text);
        final title = f.string('title') ?? '';
        final name = title.startsWith('M$n ') ? title.substring(n.length + 2) : title;
        text = _milestoneBody(
          _withoutBoardSection(
            f.set('title', _quoted(name)).inserted('project', project, after: 'id').removed('status').text,
          ),
        );
      case _Issue(:final id, :final triage):
        final f = _Front.of(text);
        if (f.string('type') == 'ticket') text = f.set('type', 'issue').text;
        // A person is `Human`, whoever it is (F-13, F-24): in waiting_on and as a Log line's author.
        if (f.list('waiting_on').isNotEmpty) text = _Front.of(text).withList('waiting_on', const ['Human']).text;
        text = text
            .replaceAllMapped(RegExp(r'^## Tickets(\r?)$', multiLine: true), (m) => '## Issues${m[1]}')
            .replaceAllMapped(_why, (m) => '## Description${m[1]}')
            .replaceAllMapped(
              RegExp(r'^(- \d{4}-\d{2}-\d{2}) \(([^,)]+)\):', multiLine: true),
              (m) => members.contains(m[2]!.trim()) ? '${m[1]} (Human):' : m[0]!,
            );
        // An epic has no exit criteria (F-26): what they said beyond its list of issues goes under its Goal.
        if (f.string('type') == 'epic') text = withoutExitCriteria(text);
        if (triage && f.string('status') != 'Triage') {
          if (!hadTriage.contains(id.split('-').first) && f.string('status') == 'Backlog') {
            // Its team had no Triage status: Backlog in Triage/ was how an issue nobody had looked at was kept.
            report.add('$id was in Triage/: its status is now Triage (was Backlog)');
            text = _Front.of(text).set('status', 'Triage').text;
          } else {
            report.add('$id was in Triage/ with status ${f.string('status')}: it is no longer in Triage');
          }
        }
      default:
        if (e.key == 'README.md') text = _Front.of(text).set('format', '2').text;
    }
    if (text != e.value) texts[to] = text;
  }
  // The guide for agents (F-39), keeping what an AGENTS.md there already says.
  final guide = withAgentGuide(notes[agentGuidePath]);
  if (guide != notes[agentGuidePath]) {
    texts[agentGuidePath] = guide;
    report.add(
      '$agentGuidePath ${notes.containsKey(agentGuidePath) ? 'now starts with' : 'added:'} how agents work in this workspace',
    );
  }
  return Migration(moves, texts, report..sort());
}

String _two(int n) => n.toString().padLeft(2, '0');
String _quoted(String s) => '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';

/// [text] without a `## Issues` section that holds nothing but board embeds (a milestone's, F-28 of version 1).
String _withoutBoardSection(String text) {
  final lines = text.split('\n');
  final start = lines.indexWhere((l) => l.trimRight() == '## Issues');
  if (start < 0) return text;
  var end = start + 1;
  while (end < lines.length && !lines[end].startsWith('## ')) {
    end++;
  }
  final inside = lines.sublist(start + 1, end).where((l) => l.trim().isNotEmpty);
  if (!inside.every((l) => RegExp(r'^!\[\[[^\]]*\]\]\s*$').hasMatch(l.trim()))) return text;
  lines.removeRange(start, end);
  return lines.join('\n');
}

/// A milestone's body with version 2's sections (F-28): `## Goal` is `## Description`, `## Summary` is
/// `## Additional notes`, and `## Exit criteria` and `## Out of scope` are gone. What a person wrote in those two is
/// kept, under Additional notes; the line every version 1 milestone was given is not.
String _milestoneBody(String text) {
  const stock = '- [ ] Every issue in the milestone is In Review or Done.';
  final lines = text.split('\n');
  final out = <String>[], kept = <String>[];
  String? dropping;
  for (final l in lines) {
    final t = l.trimRight();
    if (t.startsWith('## ')) {
      final name = t.substring(3);
      dropping = name == 'Exit criteria' || name == 'Out of scope' ? name : null;
      if (dropping != null) continue;
      out.add(switch (name) {
        'Goal' => l.replaceFirst('Goal', 'Description'),
        'Summary' => l.replaceFirst('Summary', 'Additional notes'),
        _ => l,
      });
    } else if (dropping != null) {
      if (t.isEmpty || t == stock) continue;
      if (!kept.contains('**$dropping**')) kept.addAll(['', '**$dropping**']);
      kept.add(t);
    } else {
      out.add(l);
    }
  }
  if (kept.isEmpty) return out.join('\n');
  var at = out.indexWhere((l) => l.trimRight() == '## Additional notes');
  if (at < 0) {
    while (out.isNotEmpty && out.last.trim().isEmpty) {
      out.removeLast();
    }
    out.addAll(['', '## Additional notes']);
    at = out.length - 1;
  }
  var end = at + 1;
  while (end < out.length && !out[end].startsWith('## ')) {
    end++;
  }
  while (end > at + 1 && out[end - 1].trim().isEmpty) {
    end--;
  }
  out.insertAll(end, kept);
  if (out.last.isNotEmpty) out.add('');
  return out.join('\n');
}

/// A note's frontmatter as lines: enough to read a scalar or a list and to change a key in place.
final class _Front {
  _Front(this._lines, this._end);

  factory _Front.of(String text) {
    final lines = text.split('\n');
    if (lines.isEmpty || lines.first.trimRight() != '---') return _Front(lines, 0);
    final end = lines.indexWhere((l) => l.trimRight() == '---', 1);
    return _Front(lines, end < 0 ? 0 : end);
  }

  final List<String> _lines;
  final int _end; // the closing `---`, or 0 when there is no frontmatter

  String get text => _lines.join('\n');

  /// The lines of [key]: its own and the indented ones below it.
  (int, int)? _span(String key) {
    for (var i = 1; i < _end; i++) {
      if (_fmKey.firstMatch(_lines[i])?[1] != key) continue;
      var j = i + 1;
      while (j < _end && (_lines[j].startsWith(' ') || _lines[j].startsWith('- '))) {
        j++;
      }
      return (i, j);
    }
    return null;
  }

  Iterable<String> get keys sync* {
    for (var i = 1; i < _end; i++) {
      final k = _fmKey.firstMatch(_lines[i])?[1];
      if (k != null) yield k;
    }
  }

  String? string(String key) {
    final s = _span(key);
    if (s == null) return null;
    final v = _unquote(_fmKey.firstMatch(_lines[s.$1])![2]!.trim());
    return v.isEmpty ? null : v;
  }

  List<String> list(String key) {
    final s = _span(key);
    if (s == null) return const [];
    final v = _fmKey.firstMatch(_lines[s.$1])![2]!.trim();
    if (v.startsWith('[')) {
      return [
        for (final x in v.substring(1, v.lastIndexOf(']')).split(','))
          if (x.trim().isNotEmpty) _unquote(x.trim()),
      ];
    }
    return [
      for (var i = s.$1 + 1; i < s.$2; i++)
        if (_lines[i].trimLeft().startsWith('- ')) _unquote(_lines[i].trimLeft().substring(2).trim()),
    ];
  }

  /// `list`, `number` or `text`: what a template's value makes a property (F-9 of version 1).
  String _type(String key) {
    final s = _span(key)!;
    final v = _fmKey.firstMatch(_lines[s.$1])![2]!.trim();
    final block = v.isEmpty && s.$2 > s.$1 + 1 && _lines[s.$1 + 1].trimLeft().startsWith('- ');
    if (v.startsWith('[') || block) return 'list';
    return num.tryParse(v) != null ? 'number' : 'text';
  }

  _Front set(String key, String value) {
    final s = _span(key);
    if (s == null) return this;
    final cr = _lines[s.$1].endsWith('\r') ? '\r' : '';
    return _Front([..._lines.take(s.$1), '$key: $value$cr', ..._lines.skip(s.$2)], _end - (s.$2 - s.$1 - 1));
  }

  _Front removed(String key) {
    final s = _span(key);
    if (s == null) return this;
    return _Front([..._lines.take(s.$1), ..._lines.skip(s.$2)], _end - (s.$2 - s.$1));
  }

  _Front renamed(String key, String to) {
    final s = _span(key);
    if (s == null) return this;
    return _Front([..._lines.take(s.$1), '$to${_lines[s.$1].substring(key.length)}', ..._lines.skip(s.$1 + 1)], _end);
  }

  _Front inserted(String key, String value, {required String after}) {
    if (_end == 0 || _span(key) != null) return this;
    final at = _span(after)?.$2 ?? 1;
    final cr = _lines[0].endsWith('\r') ? '\r' : '';
    return _Front([..._lines.take(at), '$key: $value$cr', ..._lines.skip(at)], _end + 1);
  }

  _Front withStatuses(List<String> statuses, {required bool changed}) =>
      changed ? withList('statuses', statuses) : this;

  /// [key] as the block list [items]; unchanged when it has no such key.
  _Front withList(String key, List<String> items) {
    final s = _span(key);
    if (s == null) return this;
    final cr = _lines[0].endsWith('\r') ? '\r' : '';
    final block = ['$key:$cr', for (final x in items) '  - $x$cr'];
    return _Front([..._lines.take(s.$1), ...block, ..._lines.skip(s.$2)], _end + block.length - (s.$2 - s.$1));
  }

  /// This template with the properties [other] has and this lacks (and its `schema` entries), before the closing
  /// `---`. A property the two type differently has no single answer.
  _Front mergedWith(_Front other, String path, String otherPath) {
    var out = this;
    for (final key in other.keys) {
      if (key == 'schema') continue;
      if (out._span(key) != null) {
        if (out._type(key) != other._type(key)) {
          throw MigrationError(
            'the issue property "$key" is a ${out._type(key)} in $path and a ${other._type(key)} in $otherPath: '
            'make them the same, then convert',
          );
        }
        continue;
      }
      final s = other._span(key)!;
      final at = out._span('schema')?.$1 ?? out._span('created')?.$1 ?? out._end;
      out = _Front([
        ...out._lines.take(at),
        ...other._lines.sublist(s.$1, s.$2),
        ...out._lines.skip(at),
      ], out._end + s.$2 - s.$1);
    }
    final theirs = other._span('schema');
    if (theirs != null) {
      final mine = out._span('schema');
      final have = mine == null ? <String>{} : {for (var i = mine.$1 + 1; i < mine.$2; i++) out._lines[i].trim()};
      final add = [
        for (var i = theirs.$1 + 1; i < theirs.$2; i++)
          if (other._lines[i].trim().isNotEmpty && !have.contains(other._lines[i].trim())) other._lines[i],
      ];
      if (add.isNotEmpty) {
        final at = mine?.$2 ?? out._span('created')?.$1 ?? out._end;
        out = _Front([
          ...out._lines.take(at),
          if (mine == null) 'schema:',
          ...add,
          ...out._lines.skip(at),
        ], out._end + add.length + (mine == null ? 1 : 0));
      }
    }
    return out;
  }

  static String _unquote(String v) {
    final t = v.endsWith('\r') ? v.substring(0, v.length - 1) : v;
    if (t.length >= 2 && ((t.startsWith('"') && t.endsWith('"')) || (t.startsWith("'") && t.endsWith("'")))) {
      return t.substring(1, t.length - 1).replaceAll(r'\"', '"').replaceAll(r'\\', r'\');
    }
    return t;
  }
}

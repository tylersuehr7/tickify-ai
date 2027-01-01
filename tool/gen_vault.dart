// Deterministic synthetic workspace in TickifyAI format v1 (TDP §4.1), for measuring performance (TAI-008). The bench
// scripts make theirs on first run, in build/bench/.
//
//   dart run tool/gen_vault.dart --issues 1000 --seed 1 --out /tmp/v1
//
// Two teams, three projects, milestones with epics, realistic properties, blocked_by chains,
// criteria and Log lines. Same --issues and --seed => byte-identical output. Uses only dart: libraries.
import 'dart:io';
import 'dart:math';

const statuses = ['Backlog', 'Todo', 'In Progress', 'In Review', 'Done', 'Canceled'];
const statusWeights = [20, 25, 10, 10, 30, 5];
const priorityNames = ['None', 'Urgent', 'High', 'Medium', 'Low'];

class TeamSpec {
  final String folder, key, name;
  final List<String> labels;
  final List<String> projects; // project names
  TeamSpec(this.folder, this.key, this.name, this.labels, this.projects);
}

final teams = [
  TeamSpec('Alpha', 'ALP', 'Alpha', ['core', 'app', 'cli', 'ux', 'perf', 'tests', 'docs'], ['Core', 'Growth']),
  TeamSpec('Beta', 'BET', 'Beta', ['frontend', 'backend', 'data', 'infra', 'compliance', 'tests'], ['Launch']),
];

const verbs = [
  'Add',
  'Fix',
  'Refactor',
  'Measure',
  'Document',
  'Remove',
  'Split',
  'Cache',
  'Validate',
  'Render',
  'Parse',
  'Index',
  'Migrate',
  'Expose',
  'Harden',
  'Profile',
  'Rename',
  'Batch',
  'Retry',
  'Stream',
];
const nouns = [
  'frontmatter writer',
  'link resolver',
  'board view',
  'issue page',
  'command palette',
  'search index',
  'file watcher',
  'claim expiry',
  'lint rule',
  'header line',
  'Log composer',
  'milestone page',
  'ID allocator',
  'conflict dialog',
  'property picker',
  'undo stack',
  'cache schema',
  'sidebar',
  'work order',
  'template parser',
  'merchant form',
  'document upload',
  'processor queue',
  'match engine',
  'audit log',
  'risk tier',
  'status tracker',
];
const qualifiers = [
  'for large vaults',
  'on cold start',
  'with retries',
  'behind a flag',
  'in the CLI',
  'in the app',
  'for epics',
  'across projects',
  'without allocations',
  'under load',
  'for triage',
  'with goldens',
  '',
];
const words = [
  'the',
  'issue',
  'file',
  'agent',
  'writes',
  'line',
  'status',
  'vault',
  'board',
  'milestone',
  'review',
  'parse',
  'cache',
  'link',
  'title',
  'and',
  'only',
  'when',
  'never',
  'every',
  'change',
  'keeps',
  'order',
  'hash',
  'atomic',
  'rename',
  'test',
  'golden',
  'fixture',
  'budget',
  'measure',
  'frame',
  'list',
  'scroll',
  'index',
  'warm',
  'cold',
  'open',
  'claim',
  'session',
  'evidence',
  'criterion',
  'property',
  'label',
  'priority',
  'blocked',
  'ready',
];

late Random rng;

T pick<T>(List<T> xs) => xs[rng.nextInt(xs.length)];

String weighted(List<String> xs, List<int> w) {
  final total = w.reduce((a, b) => a + b);
  var r = rng.nextInt(total);
  for (var i = 0; i < xs.length; i++) {
    r -= w[i];
    if (r < 0) return xs[i];
  }
  return xs.last;
}

String sentence([int min = 6, int max = 16]) {
  final n = min + rng.nextInt(max - min + 1);
  final ws = List.generate(n, (_) => pick(words));
  final s = ws.join(' ');
  return '${s[0].toUpperCase()}${s.substring(1)}.';
}

String paragraph([int sentences = 3]) => List.generate(sentences, (_) => sentence()).join(' ');

String title() {
  final q = pick(qualifiers);
  return '${pick(verbs)} ${pick(nouns)}${q.isEmpty ? '' : ' $q'}';
}

String sanitize(String t) => t.replaceAll(RegExp(r'[\\/:*?"<>|#^\[\]]'), '-').replaceAll(RegExp(r'\s+'), ' ').trim();

String date(int dayOffset) {
  final d = DateTime.utc(2026, 1, 1).add(Duration(days: dayOffset));
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

String issueId(String key, int n) => '$key-${n.toString().padLeft(3, '0')}';

String yamlList(String key, List<String> items, {bool quote = false}) {
  if (items.isEmpty) return '$key: []';
  return '$key:\n${items.map((i) => quote ? '  - "$i"' : '  - $i').join('\n')}';
}

class Issue {
  final String team, key, id, title, projectDir, projectName;
  final int number, milestone;
  final bool epic;
  String status = 'Todo';
  int priority = 3;
  List<String> labels = [];
  List<Issue> blockedBy = [];
  Issue? parent;
  List<String> waitingOn = [];
  int createdDay = 0;
  Issue(this.team, this.key, this.number, this.title, this.projectDir, this.projectName, this.milestone, this.epic)
    : id = issueId(key, number);
  String get file => '$id ${sanitize(title)}';
  String get link => '[[$file]]';
}

final files = <String, String>{};

void main(List<String> args) {
  var n = 1000, seed = 1;
  String? out;
  for (var i = 0; i < args.length; i++) {
    switch (args[i]) {
      case '--issues':
        n = int.parse(args[++i]);
      case '--seed':
        seed = int.parse(args[++i]);
      case '--out':
        out = args[++i];
    }
  }
  if (out == null) {
    stderr.writeln('usage: dart run tool/gen_vault.dart --issues N --seed S --out <dir>');
    exit(1);
  }
  rng = Random(seed);
  generate(n);
  final root = Directory(out);
  if (root.existsSync()) root.deleteSync(recursive: true);
  final paths = files.keys.toList()..sort();
  for (final p in paths) {
    final f = File('${root.path}/$p');
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(files[p]!);
  }
  final issueCount = paths.where((p) => p.contains('/Issues/')).length;
  stdout.writeln(
    'wrote ${paths.length} files ($issueCount issues, ${teams.length} teams, '
    '${teams.fold<int>(0, (a, t) => a + t.projects.length)} projects) to ${root.path}',
  );
}

void generate(int total) {
  files['README.md'] =
      '''---
type: workspace
title: "Generated workspace"
format: 1
updated: ${date(300)}
---

# Generated workspace

Synthetic workspace from `tool/gen_vault.dart` (TAI-008). Not real data.
''';
  // Split issues across projects: 40% / 30% / 30%.
  final shares = [0.4, 0.3, 0.3];
  var projectIndex = 0, allocated = 0;
  for (final t in teams) {
    var next = 1;
    files['${t.folder}/README.md'] = teamReadme(t);
    for (var pi = 0; pi < t.projects.length; pi++) {
      final count = projectIndex == shares.length - 1 ? total - allocated : (total * shares[projectIndex]).round();
      allocated += count;
      projectIndex++;
      final pid = 'P-${t.key}-${(pi + 1).toString().padLeft(3, '0')}';
      final pname = t.projects[pi];
      final pdir = '${t.folder}/Projects/$pid $pname';
      next = project(t, pid, pname, pdir, count, next);
    }
  }
}

String teamReadme(TeamSpec t) =>
    '''---
type: team
key: ${t.key}
name: ${t.name}
format: 1
${yamlList('statuses', statuses)}
${yamlList('resolves_blockers', ['In Review', 'Done', 'Canceled'])}
${yamlList('agent_forbidden_statuses', ['Done'])}
claim_ttl_hours: 8
${yamlList('labels', t.labels)}
${yamlList('members', ['Tyler'])}
${yamlList('agents', ['claude'])}
updated: ${date(300)}
---

# ${t.name} (${t.key})

Generated team.
''';

int project(TeamSpec t, String pid, String pname, String pdir, int count, int firstNumber) {
  const milestones = 6;
  files['$pdir/README.md'] =
      '''---
type: project
id: $pid
title: "$pname"
team: ${t.key}
status: Active
lead: Tyler
target_date:
repos: []
updated: ${date(300)}
---

# $pid $pname

Generated project.
''';
  files['$pdir/Board.base'] =
      '''filters:
  and:
    - file.inFolder("$pdir/Issues")
views:
  - type: table
    name: All
    order:
      - file.name
      - status
      - milestone
    sort:
      - property: file.name
        direction: ASC
''';
  files['$pdir/Templates/Issue.md'] =
      '''---
id: ${t.key}-000
title: ""
type: issue
status: Backlog
milestone: M1
priority: 3
labels: []
blocked_by: []
parent:
waiting_on: []
estimate:
created: YYYY-MM-DD
updated: YYYY-MM-DD
---

# ${t.key}-000 Title

## Why

## Scope

## Acceptance criteria
- [ ]

## Log
- YYYY-MM-DD: created.
''';
  final perMilestone = (count / milestones).ceil();
  final issues = <Issue>[];
  var number = firstNumber;
  for (var m = 0; m < milestones && issues.length < count; m++) {
    final noun = pick(nouns);
    final mname = 'M$m ${noun[0].toUpperCase()}${noun.substring(1)}';
    final epic = Issue(t.folder, t.key, number++, 'Milestone $m epic', pdir, pname, m, true);
    issues.add(epic);
    final inMilestone = <Issue>[epic];
    final remaining = min(perMilestone - 1, count - issues.length);
    for (var k = 0; k < remaining; k++) {
      final i = Issue(t.folder, t.key, number++, title(), pdir, pname, m, false);
      i.parent = epic;
      // blocked_by: 0-2 earlier issues in the same milestone (chains), sometimes the previous milestone's epic.
      final candidates = inMilestone.where((x) => !x.epic).toList();
      final nb = candidates.isEmpty ? 0 : rng.nextInt(3);
      for (var b = 0; b < nb; b++) {
        final c = pick(candidates);
        if (!i.blockedBy.contains(c)) i.blockedBy.add(c);
      }
      inMilestone.add(i);
      issues.add(i);
    }
    final exits = List.generate(3 + rng.nextInt(3), (_) => '- [${rng.nextBool() ? 'x' : ' '}] ${sentence(5, 10)}');
    files['$pdir/Milestones/$mname.md'] =
        '''---
id: M$m
title: "$mname"
status: ${m < 2
            ? 'Done'
            : m < 4
            ? 'In Progress'
            : 'Planned'}
target_date: ${date(30 * (m + 1))}
updated: ${date(300)}
---

# $mname

## Goal
${paragraph(2)}

## Exit criteria
${exits.join('\n')}

## Out of scope
- ${sentence(4, 8)}

## Issues
![[$pdir/Board.base#M$m]]

## Summary
${m < 2 ? paragraph(3) : 'Written when the milestone reaches `In Review`.'}
''';
  }
  for (final i in issues) {
    i.status = i.epic ? (i.milestone < 2 ? 'Done' : 'In Progress') : weighted(statuses, statusWeights);
    i.priority = rng.nextInt(5);
    i.labels = {for (var k = 0; k < rng.nextInt(3); k++) pick(t.labels)}.toList();
    i.waitingOn = rng.nextInt(20) == 0 ? ['Tyler'] : [];
    i.createdDay = i.milestone * 30 + rng.nextInt(30);
    files['${i.projectDir}/Issues/${i.file}.md'] = issueText(i, issues);
  }
  return number;
}

String issueText(Issue i, List<Issue> all) {
  final mname = files.keys
      .firstWhere((k) => k.startsWith('${i.projectDir}/Milestones/M${i.milestone} '))
      .split('/')
      .last
      .replaceAll('.md', '');
  final milestoneLink = '[[${i.projectDir}/Milestones/$mname|$mname]]';
  final header = StringBuffer('**Milestone:** $milestoneLink · **Priority:** ${priorityNames[i.priority]}');
  header.write(i.epic ? ' · **Epic**' : (i.parent != null ? ' · **Parent:** ${i.parent!.link}' : ''));
  final claimed = i.status == 'In Progress' && !i.epic && rng.nextBool();
  final nCrit = 2 + rng.nextInt(4);
  final done = i.status == 'Done' || i.status == 'In Review';
  final criteria = List.generate(nCrit, (k) {
    final checked = done || (i.status == 'In Progress' && rng.nextBool());
    return '- [${checked ? 'x' : ' '}] ${sentence(6, 14)} (test `${pick(words)}_${pick(words)}`)';
  });
  final nLog = 1 + rng.nextInt(6);
  final log = <String>['- ${date(i.createdDay)}: created.'];
  for (var k = 1; k < nLog; k++) {
    final agent = rng.nextInt(3) != 0;
    final who = agent ? ' (agent, session ${i.key.toLowerCase()}-m${i.milestone}-${1 + rng.nextInt(4)})' : '';
    log.add('- ${date(i.createdDay + k)}$who: ${sentence(8, 24)}');
  }
  final updatedDay = i.createdDay + nLog - 1;
  final sections = i.epic
      ? '''## Goal
${paragraph(2)}

## Exit criteria
${criteria.join('\n')}

## Issues
${all.where((x) => x.parent == i).toList().asMap().entries.map((e) => '${e.key + 1}. ${e.value.link}').join('\n')}'''
      : '''## Why
${paragraph(2)}

## Scope
${List.generate(1 + rng.nextInt(4), (_) => '- ${sentence(6, 18)}').join('\n')}

## Out of scope
- ${sentence(5, 12)}

## Docs
- [[${i.projectDir}/README|Project README]]

## Acceptance criteria
${criteria.join('\n')}''';
  return '''---
id: ${i.id}
title: "${i.title}"
type: ${i.epic ? 'epic' : 'issue'}
status: ${i.status}
milestone: M${i.milestone}
priority: ${i.priority}
${yamlList('labels', i.labels)}
${yamlList('blocked_by', i.blockedBy.map((b) => b.link).toList(), quote: true)}
parent:${i.parent == null ? '' : ' "${i.parent!.link}"'}
${yamlList('waiting_on', i.waitingOn)}
${claimed ? 'claimed_by: claude/${i.key.toLowerCase()}-m${i.milestone}-1\nclaimed_at: ${date(updatedDay)}T09:00:00-05:00\n' : ''}estimate: ${(1 + rng.nextInt(8)) / 4}
created: ${date(i.createdDay)}
updated: ${date(updatedDay)}
---

# ${i.id} ${i.title}

$header

$sections

## Log
${log.join('\n')}
''';
}

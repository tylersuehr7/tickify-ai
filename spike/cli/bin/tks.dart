// TAI-009 spike: how fast is a cold Dart AOT process at the two things agents do most?
//   tks set  <ID> <key> <value> --workspace <dir>   rewrite one frontmatter scalar (temp + rename, base-hash check)
//   tks next <project-dir>      --workspace <dir>   first ready issue in ID order
// Reads only the files it needs (TDP TD-9). Throwaway; no argument validation.
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';

String hash(List<int> bytes) => sha256.convert(bytes).toString();

void main(List<String> args) {
  final ws = args[args.indexOf('--workspace') + 1];
  switch (args[0]) {
    case 'set':
      exit(setCmd(ws, args[1], args[2], args[3]));
    case 'next':
      exit(nextCmd(ws, args[1]));
  }
}

/// Finds `<ID> *.md` in the team whose README has `key: <prefix>`.
File? findIssue(String ws, String id) {
  final key = id.substring(0, id.indexOf('-'));
  for (final team in Directory(ws).listSync().whereType<Directory>()) {
    final readme = File('${team.path}/README.md');
    if (!readme.existsSync()) continue;
    final head = readme.readAsStringSync();
    if (!head.contains('\nkey: $key\n')) continue;
    final dirs = <Directory>[Directory('${team.path}/Triage')];
    final projects = Directory('${team.path}/Projects');
    if (projects.existsSync()) {
      dirs.addAll(projects.listSync().whereType<Directory>().map((p) => Directory('${p.path}/Issues')));
    }
    for (final d in dirs) {
      if (!d.existsSync()) continue;
      for (final f in d.listSync()) {
        final name = f.uri.pathSegments.last;
        if (name.startsWith('$id ') && name.endsWith('.md')) return File(f.path);
      }
    }
  }
  return null;
}

int setCmd(String ws, String id, String key, String value) {
  final f = findIssue(ws, id);
  if (f == null) {
    stderr.writeln('NOT_FOUND $id');
    return 2;
  }
  final bytes = f.readAsBytesSync();
  final base = hash(bytes);
  final lines = const LineSplitter().convert(utf8.decode(bytes));
  final end = lines.indexOf('---', 1);
  var changed = false;
  for (var i = 1; i < end; i++) {
    if (lines[i].startsWith('$key:')) {
      lines[i] = '$key: $value';
      changed = true;
    } else if (lines[i].startsWith('updated:')) {
      final d = DateTime.now();
      lines[i] = 'updated: ${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
    }
  }
  if (!changed) {
    stderr.writeln('NO_KEY $key');
    return 3;
  }
  final out = '${lines.join('\n')}\n';
  // Base-hash check right before the rename (TD-4), then atomic replace.
  if (hash(f.readAsBytesSync()) != base) {
    stderr.writeln('CONFLICT');
    return 4;
  }
  final tmp = File('${f.parent.path}/.tickify-tmp-${f.uri.pathSegments.last}');
  tmp.writeAsStringSync(out, flush: true);
  tmp.renameSync(f.path);
  stdout.writeln('$id $key=$value');
  return 0;
}

class Fm {
  final String id, status, type;
  final List<String> blockedBy, waitingOn;
  final bool claimed;
  Fm(this.id, this.status, this.type, this.blockedBy, this.waitingOn, this.claimed);
}

/// Minimal frontmatter scan: scalars plus block lists, which is all `next` needs.
Fm scan(String text) {
  final lines = const LineSplitter().convert(text);
  final end = lines.indexOf('---', 1);
  final scalars = <String, String>{};
  final lists = <String, List<String>>{};
  String? current;
  for (var i = 1; i < end; i++) {
    final l = lines[i];
    if (l.startsWith('  - ') && current != null) {
      lists[current]!.add(l.substring(4).replaceAll('"', ''));
      continue;
    }
    final c = l.indexOf(':');
    if (c < 0) continue;
    final k = l.substring(0, c), v = l.substring(c + 1).trim();
    current = k;
    lists[k] = [];
    scalars[k] = v;
  }
  String linkId(String link) => link.replaceAll('[[', '').split(' ').first;
  return Fm(scalars['id']!, scalars['status'] ?? '', scalars['type'] ?? 'issue',
      (lists['blocked_by'] ?? []).map(linkId).toList(), lists['waiting_on'] ?? [], scalars.containsKey('claimed_by'));
}

int nextCmd(String ws, String projectDir) {
  final dir = Directory('$ws/$projectDir/Issues');
  final all = <String, Fm>{};
  for (final f in dir.listSync()) {
    if (!f.path.endsWith('.md')) continue;
    final fm = scan(File(f.path).readAsStringSync());
    all[fm.id] = fm;
  }
  const resolved = {'In Review', 'Done', 'Canceled'};
  int num(String id) => int.parse(id.substring(id.indexOf('-') + 1));
  final ids = all.keys.toList()..sort((a, b) => num(a).compareTo(num(b)));
  for (final id in ids) {
    final i = all[id]!;
    if (i.type == 'epic' || i.status != 'Todo' || i.claimed || i.waitingOn.isNotEmpty) continue;
    if (i.blockedBy.every((b) => resolved.contains(all[b]?.status))) {
      stdout.writeln(id);
      return 0;
    }
  }
  stdout.writeln('null');
  return 0;
}

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/data/workspace_loader.dart';
import 'package:tickify_app/data/workspace_repository.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/fixture.dart';

String summary(Workspace w) => [
  for (final i in w.issues.values.toList()..sort((a, b) => a.id.compareTo(b.id)))
    '${i.id} ${i.status} ${i.note.hash} ${w.index.blocks(i.id)} ${w.index.children(i.id)}',
].join('\n');

void main() {
  late String ws, support;
  setUp(() {
    ws = copyFixture();
    support = Directory.systemTemp.createTempSync('tks_app_support_').path;
  });
  tearDown(() {
    Directory(ws).deleteSync(recursive: true);
    Directory(support).deleteSync(recursive: true);
  });

  test('the installed app keeps its own folder; debug runs keep theirs, so they never share recents or history', () {
    final home = Platform.environment['HOME']!;
    expect(appSupportDir(release: true), '$home/Library/Application Support/TickifyAI');
    expect(appSupportDir(release: false), '$home/Library/Application Support/TickifyAI Dev');
    expect(appSupportDir(), appSupportDir(release: false)); // tests run in debug
  });

  test('a file that can\'t be read during a load (moved, deleted, no permission) is skipped, not fatal', () async {
    final f = File('$ws/Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md');
    Process.runSync('chmod', ['000', f.path]);
    addTearDown(() => Process.runSync('chmod', ['644', f.path]));
    final c = WorkspaceRepository(supportDir: support);
    await c.open(ws);
    expect(c.error, isNull);
    expect(c.workspace!.issue('ORB-007'), isNull);
    expect(c.workspace!.issue('ORB-008'), isNotNull);
    await c.search?.close();
  });

  test('cold open parses everything; warm open takes everything from the cache; both equal a direct load', () async {
    final direct = await loadWorkspace(LocalFs(ws));
    final c = WorkspaceRepository(supportDir: support);
    await c.open(ws);
    expect(c.error, isNull);
    expect((c.lastLoad!.parsed, c.lastLoad!.cached), (45, 0)); // 42 notes + 3 templates
    expect(summary(c.workspace!), summary(direct));
    final c2 = WorkspaceRepository(supportDir: support);
    await c2.open(ws);
    expect((c2.lastLoad!.parsed, c2.lastLoad!.cached), (0, 45));
    expect(summary(c2.workspace!), summary(direct));
    expect(c2.recents.last(), c.root);
  });

  test('a changed, an added and a removed file are re-read; the rest come from the cache', () async {
    final c = WorkspaceRepository(supportDir: support);
    await c.open(ws);
    final lint = File('$ws/Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md');
    lint.writeAsStringSync(lint.readAsStringSync().replaceFirst('status: Todo', 'status: In Progress'));
    File('$ws/Orbit/Resources/New.md').writeAsStringSync('# New\n');
    File('$ws/Orbit/Resources/Vision.md').deleteSync();
    await c.reload();
    expect((c.lastLoad!.parsed, c.lastLoad!.cached), (2, 43));
    expect(c.workspace!.issue('ORB-007')!.status, 'In Progress');
    expect(summary(c.workspace!), summary(await loadWorkspace(LocalFs(ws))));
  });
}

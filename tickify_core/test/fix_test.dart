import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/edits.dart';

final now = DateTime.parse('2026-11-12T10:00:00-05:00');
final clock = Clock.fixed(now, offset: const Duration(hours: -5));
final fixtures = '${Directory.current.path}/../fixtures';

Map<String, String> readTree(String root) {
  final dir = Directory(root);
  if (!dir.existsSync()) return {};
  return {
    for (final f in dir.listSync(recursive: true).whereType<File>())
      f.path.substring(root.length + 1): f.readAsStringSync(),
  };
}

Map<String, String> overlay(String dir) {
  final files = readTree('$fixtures/lint/_base');
  final over = readTree(dir);
  for (final p in (over.remove('_delete.txt') ?? '').split('\n').where((l) => l.isNotEmpty)) {
    files.remove(p);
  }
  return {...files, ...over};
}

/// Fixable rules → the lint fixture whose fail case they fix.
const fixable = {
  'filename-mismatch': 'filename-mismatch',
  'h1-mismatch': 'h1-mismatch',
  'header-line-mismatch': 'header-line-mismatch',
  'header-line-missing': 'header-line-missing',
  'updated-stale': 'updated-stale',
  'yaml-unquoted-link': 'yaml-unquoted-link',
  'claim-stale': 'claim-stale',
  'claim-invalid': 'claim-invalid',
  'claim-incomplete': 'claim-incomplete',
  'triage-milestone': 'triage-milestone',
  'blocker-canceled': 'blocker-canceled',
  'link-case': 'link-case',
  'link-unresolved': 'link-unresolved-renamed',
  'board-view-missing': 'board-view-missing',
  'board-folder-stale': 'board-folder-stale',
};

void main() {
  for (final MapEntry(key: code, value: source) in fixable.entries) {
    test('$code: applying the fix clears the rule (golden goldens/fixes/$source)', () {
      final lintCase = Directory('$fixtures/lint/$source/fail');
      final files = lintCase.existsSync() ? overlay(lintCase.path) : overlay('test/goldens/fixes/$source/overlay');
      final ws = buildWorkspace(files);
      final problems = lint(ws, now: now).where((p) => p.code == code).toList();
      expect(problems, isNotEmpty);
      final fixes = [for (final p in problems) p.fix];
      expect(fixes, everyElement(isNotNull), reason: 'every $code problem offers a fix');
      final r = plan(ws, Batch(fixes.cast<Edit>()), const Human('Tyler'), clock);
      expect(r, isA<Planned>(), reason: r is Rejected ? '${r.problem}' : null);
      final p = (r as Planned).plan;
      final after = applyInMemory(files, p.changes);
      expect(lint(buildWorkspace(after), now: now).where((x) => x.code == code).map((x) => '$x'), isEmpty);
      // Golden of the file change.
      final changed = {
        for (final e in after.entries)
          if (files[e.key] != e.value) e.key: e.value,
      };
      final dir = Directory('test/goldens/fixes/$source/after');
      if (Platform.environment['UPDATE_GOLDENS'] == '1') {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
        changed.forEach(
          (path, text) => File('${dir.path}/$path')
            ..parent.createSync(recursive: true)
            ..writeAsStringSync(text),
        );
      }
      expect(changed, readTree(dir.path));
      expect(applyInMemory(after, p.inverse.changes), files);
    });
  }

  test('rules without a single right answer offer no fix', () {
    for (final code in [
      'status-unknown',
      'label-unknown',
      'milestone-unknown',
      'in-review-open-criteria',
      'conflict-copy',
      'blocked-by-cycle',
      'priority-invalid',
      'type-invalid',
      'link-ambiguous',
      'property-extra',
      'log-author-unknown',
    ]) {
      final ws = buildWorkspace(overlay('$fixtures/lint/$code/fail'));
      final problems = lint(ws, now: now).where((p) => p.code == code).toList();
      expect(problems, isNotEmpty, reason: code);
      expect(problems.map((p) => p.fix), everyElement(isNull), reason: code);
    }
    // The original link-unresolved case names issues that don't exist: no fix.
    final ws = buildWorkspace(overlay('$fixtures/lint/link-unresolved/fail'));
    expect(lint(ws, now: now).where((p) => p.code == 'link-unresolved').map((p) => p.fix), everyElement(isNull));
  });

  test('an issue with a parent but no milestone settles: its fixed header line keeps the parent (F-21)', () {
    const path = 'Lint/Projects/P-LNT-001 Main/Issues/LNT-002 First.md';
    final files = overlay('/nonexistent');
    files[path] = files[path]!
        .replaceFirst('milestone: M1\n', '')
        .replaceFirst(RegExp(r'\*\*Milestone:\*\*.*\n'), '**Priority:** Medium\n');
    var ws = buildWorkspace(files);
    expect(lint(ws, now: now).map((p) => p.code), ['header-line-mismatch']);
    final r = plan(ws, lint(ws, now: now).single.fix!, const Human('Tyler'), clock);
    final after = applyInMemory(files, (r as Planned).plan.changes);
    expect(after[path], contains('\n**Priority:** Medium · **Parent:** [[LNT-001 Epic]]\n'));
    ws = buildWorkspace(after);
    expect(lint(ws, now: now).map((p) => '$p'), isEmpty);
  });

  test('an epic with no milestone keeps **Epic** in its header line', () {
    const path = 'Lint/Projects/P-LNT-001 Main/Issues/LNT-001 Epic.md';
    final files = overlay('/nonexistent');
    files[path] = files[path]!
        .replaceFirst('milestone: M1\n', '')
        .replaceFirst(RegExp(r'\*\*Milestone:\*\*.*\n'), '**Priority:** Medium · **Epic**\n');
    expect(lint(buildWorkspace(files), now: now).map((p) => '$p'), isEmpty);
    final r = plan(buildWorkspace(files), const Touch('LNT-001'), const Human('Tyler'), clock);
    final after = applyInMemory(files, (r as Planned).plan.changes);
    expect(after[path], contains('\n**Priority:** Medium · **Epic**\n'));
  });

  test('a fix for one milestone\'s missing view adds every missing one, once, in a batch', () {
    final files = overlay('$fixtures/lint/board-view-missing/fail');
    files['Lint/Projects/P-LNT-001 Main/Milestones/M3 Three.md'] =
        files['Lint/Projects/P-LNT-001 Main/Milestones/M2 Two.md']!.replaceAll('M2', 'M3').replaceAll('Two', 'Three');
    final ws = buildWorkspace(files);
    final fixes = [for (final p in lint(ws, now: now)) p.fix!];
    expect(fixes, hasLength(2));
    final after = applyInMemory(files, (plan(ws, Batch(fixes), const Human('Tyler'), clock) as Planned).plan.changes);
    final board = after['Lint/Projects/P-LNT-001 Main/Board.base']!;
    expect(RegExp(r'name: M2\n').allMatches(board), hasLength(1));
    expect(RegExp(r'name: M3\n').allMatches(board), hasLength(1));
    expect(lint(buildWorkspace(after), now: now).map((p) => '$p'), isEmpty);
  });
}

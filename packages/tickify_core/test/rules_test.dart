import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

final now = DateTime.parse('2026-11-10T12:00:00-05:00'); // EXPECTED-vault-v1.md's NOW

void main() {
  late Map<String, String> files;
  late Workspace ws;
  setUpAll(() async {
    final fs = LocalFs('${Directory.current.path}/../../fixtures/vault-v1');
    files = {for (final e in await fs.list()) e.path: (await fs.read(e.path))!};
    ws = buildWorkspace(files);
  });

  test('ready at NOW (EXPECTED)', () {
    expect(ws.issues.values.where((i) => isReady(ws, i, now)).map((i) => i.id).toSet(), {
      'ORB-007',
      'ORB-011',
      'ORB-013',
      'ORB-019',
      'HAR-004',
      'HAR-007',
      'HAR-008',
    });
  });

  test('claim liveness at NOW (EXPECTED)', () {
    expect(
      {
        for (final id in ['ORB-004', 'ORB-015', 'ORB-011', 'HAR-004']) id: isClaimLive(ws, ws.issue(id)!, now),
      },
      {'ORB-004': true, 'ORB-015': true, 'ORB-011': false, 'HAR-004': false},
    );
  });

  group('next at NOW (EXPECTED)', () {
    const cases = {
      ('P-ORB-001', 'M0'): 'ORB-007',
      ('P-ORB-001', 'M1'): 'ORB-011',
      ('P-ORB-001', null): 'ORB-007',
      ('P-ORB-002', 'M1'): null,
      ('P-ORB-002', null): null,
      ('P-HAR-001', 'M1'): 'HAR-004',
      ('P-HAR-001', 'M2'): 'HAR-007',
      ('P-HAR-001', null): 'HAR-004',
    };
    cases.forEach((key, expected) {
      test('${key.$1} ${key.$2 ?? '(project)'} → $expected', () {
        expect(nextIssue(ws, ws.project(key.$1)!, milestone: key.$2, now: now)?.id, expected);
      });
    });
  });

  group('claim expiry boundary (F-18)', () {
    Workspace withClaim(String at, {String ttl = '8'}) {
      const path = 'Orbit/Projects/P-ORB-001 Engine/Issues/ORB-007 Lint.md';
      final text = files[path]!.replaceFirst(
        'waiting_on: []\n',
        'waiting_on: []\nclaimed_by: claude/x\nclaimed_at: $at\n',
      );
      final team = files['Orbit/README.md']!.replaceFirst('claim_ttl_hours: 8', 'claim_ttl_hours: $ttl');
      return buildWorkspace({...files, path: text, 'Orbit/README.md': team});
    }

    test('exactly the TTL old: expired', () {
      final w = withClaim('2026-11-10T04:00:00-05:00');
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isFalse);
      expect(nextIssue(w, w.project('P-ORB-001')!, milestone: 'M0', now: now)?.id, 'ORB-007');
    });
    test('one minute younger: live, and next moves on', () {
      final w = withClaim('2026-11-10T04:01:00-05:00');
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isTrue);
      expect(nextIssue(w, w.project('P-ORB-001')!, milestone: 'M0', now: now)?.id, isNull);
    });
    test('fractional TTL and offsets', () {
      final w = withClaim('2026-11-10T16:31:00Z', ttl: '0.5'); // 29 min old at NOW (17:00Z)
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isTrue);
      expect(isClaimLive(w, w.issue('ORB-007')!, now.add(const Duration(minutes: 1))), isFalse);
    });
    test('an unreadable claimed_at counts as live', () {
      final w = withClaim('yesterday-ish');
      expect(isClaimLive(w, w.issue('ORB-007')!, now), isTrue);
    });
  });

  group('checkStatusChange (AG-4)', () {
    const agent = Agent('claude', 'tai-m1-1');
    const lead = Human('Tyler');
    String result(RuleResult r) => r is Refused ? r.problem.code : 'allowed';

    test('agents may not set Done; the lead may', () {
      final i = ws.issue('ORB-003')!; // In Review, every criterion checked
      expect(result(checkStatusChange(ws, i, 'Done', agent)), 'rule-forbidden-status');
      expect(result(checkStatusChange(ws, i, 'Done', lead)), 'allowed');
    });
    test('In Review needs every criterion checked for agents; the lead may anyway', () {
      final open = ws.issue('ORB-007')!; // one open criterion
      expect(result(checkStatusChange(ws, open, 'In Review', agent)), 'rule-criteria-open');
      expect(result(checkStatusChange(ws, open, 'In Review', lead)), 'allowed');
      expect(result(checkStatusChange(ws, ws.issue('HAR-003')!, 'In Review', agent)), 'allowed'); // all checked
    });
    test('unknown statuses are refused for everyone; ordinary moves are allowed', () {
      expect(result(checkStatusChange(ws, ws.issue('ORB-007')!, 'Doing', lead)), 'rule-status-unknown');
      expect(result(checkStatusChange(ws, ws.issue('ORB-007')!, 'In Progress', agent)), 'allowed');
    });
    test('Harbor uses the F-5 default forbidden statuses', () {
      expect(result(checkStatusChange(ws, ws.issue('HAR-003')!, 'Done', agent)), 'rule-forbidden-status');
    });
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/agents/agents_rules.dart';
import 'package:tickify_core/tickify_core.dart';

import '../support/fixture.dart';

/// The Agents view's rules: live and stalled claims, what waits on you, agents' recent Log lines.
void main() {
  late Workspace ws;
  setUpAll(() async => ws = await fixtureWorkspace());

  // The fixture's claims: ORB-004 (09:00), ORB-011 (Nov 9 12:00), ORB-015 (10:30; Orbit's TTL is 8h), HAR-004
  // (07:00; Harbor's is 4h).
  final now = DateTime.parse('2026-11-10T12:00:00-05:00');

  test('live claims, newest first; expired ones, still held, are stalled', () {
    final o = agentsOverview(ws, now);
    expect([for (final c in o.working) c.issue.id], ['ORB-015', 'ORB-004']);
    expect([for (final c in o.stalled) c.issue.id], ['ORB-011', 'HAR-004']);
    final c = o.working.first;
    expect((c.agent, c.session, c.live), ('claude', 'orb-d1-1', true));
    expect(c.lastLog?.text, 'install steps done.');
    expect(c.criteria, greaterThan(0));
    expect(liveClaimCount(ws, now), 2);
  });

  test('what waits on Human: open issues with a waiting_on, with the question', () {
    final o = agentsOverview(ws, now);
    final w = o.waiting.singleWhere((w) => w.issue.id == 'ORB-005');
    expect(w.lastLog?.text, 'Question for Tyler: case-insensitive fallback?');
    // Whoever the person is: nothing is compared to a name.
    expect([for (final w in o.waiting) w.issue.waitingOn], everyElement([waitingOnHuman]));
  });

  test('activity: agents\' Log lines from the last week, newest first, named by their session\'s claim', () {
    final o = agentsOverview(ws, now);
    expect(
      [for (final a in o.activity) (a.issue.id, a.entry.date)],
      [('ORB-015', '2026-11-10'), ('HAR-003', '2026-11-06'), ('ORB-005', '2026-11-06'), ('ORB-003', '2026-11-05')],
    );
    expect(o.activity[0].agent, 'claude'); // session orb-d1-1 is claude's claim
    expect(o.activity[1].agent, 'codex'); // har-m1-1 is named codex's in HAR-002's Log
    expect(o.activity[2].agent, 'agent'); // nothing says whose orb-m0-2 was
    // A person's line (Sam's review) and the lead's (no author) are not agents'.
    expect(o.activity.where((a) => a.entry.author == 'Sam'), isEmpty);
    // A week back from Nov 10 starts Nov 4: ORB-002's Nov 3 line is too old.
    expect(o.activity.where((a) => a.issue.id == 'ORB-002'), isEmpty);
  });

  test('who wrote a Log line', () {
    const agents = {'claude', 'codex'};
    LogEntry line(String? author, [String? session]) => LogEntry('2026-11-10', author, session, 'x', 0);
    expect(agentOf(line('codex'), agents, {}), 'codex');
    expect(agentOf(line('agent', 's1'), agents, {'s1': 'claude'}), 'claude');
    expect(agentOf(line('agent'), agents, {}), 'agent');
    expect(agentOf(line('Sam'), agents, {}), isNull);
    expect(agentOf(line(null), agents, {}), isNull);
  });

  test('claims split into agent and session; elapsed reads short', () {
    expect(splitClaim('claude/orb-m1-1'), (agent: 'claude', session: 'orb-m1-1'));
    expect(splitClaim('claude'), (agent: 'claude', session: null));
    final t = DateTime(2026, 11, 10, 9);
    expect(elapsed(t, t.add(const Duration(seconds: 20))), 'just now');
    expect(elapsed(t, t.add(const Duration(minutes: 12))), '12m');
    expect(elapsed(t, t.add(const Duration(hours: 3))), '3h');
    expect(elapsed(t, t.add(const Duration(hours: 3, minutes: 5))), '3h 5m');
    expect(elapsed(t, t.add(const Duration(days: 2, hours: 4))), '2d 4h');
  });
}

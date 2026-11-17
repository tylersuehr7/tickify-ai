import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

import 'support/golden.dart';

const path = 'T/Projects/P-T-001 X/Issues/T-004 Parse body.md';

void main() {
  goldens('body', (before, edit) async {
    var text = before;
    for (final op in (edit['ops']! as List).cast<Map<String, Object?>>()) {
      final n = parseNote(path, text);
      final r = switch (op['op']) {
        'header' => setHeaderLine(n, op['value']! as String),
        'h1' => setH1(n, op['value']! as String),
        'toggle' => toggleCriterion(n, op['index']! as int, op['checked']! as bool),
        'criterion' => addCriterion(
          n,
          op['value']! as String,
          section: (op['section'] as String?) ?? 'Acceptance criteria',
        ),
        'log' => appendLog(n, op['value']! as String),
        _ => throw ArgumentError(op['op']),
      };
      if (r is TextRefused) return (text: null, refusal: r.problem.code);
      text = (r as TextOk).text;
    }
    return (text: text, refusal: null);
  });

  test('header line variants (F-21)', () {
    const m = '[[P/Milestones/M1 One|M1 One]]';
    expect(formatHeaderLine(priorityName: 'Urgent'), '**Priority:** Urgent');
    expect(formatHeaderLine(milestoneLink: m, priorityName: 'Low'), '**Milestone:** $m · **Priority:** Low');
    expect(
      formatHeaderLine(milestoneLink: m, priorityName: 'High', epic: true, parentLink: '[[X]]'),
      '**Milestone:** $m · **Priority:** High · **Epic**',
    );
    expect(
      formatHeaderLine(milestoneLink: m, priorityName: 'High', parentLink: '[[T-1 Epic]]'),
      '**Milestone:** $m · **Priority:** High · **Parent:** [[T-1 Epic]]',
    );
    // No milestone (Triage, or a project issue not in one yet): the parent and Epic are still written.
    expect(
      formatHeaderLine(priorityName: 'High', parentLink: '[[T-1 Epic]]'),
      '**Priority:** High · **Parent:** [[T-1 Epic]]',
    );
    expect(formatHeaderLine(priorityName: 'Low', epic: true), '**Priority:** Low · **Epic**');
  });
}

import 'package:tickify_core/tickify_core.dart';

import 'support/golden.dart';

const path = 'T/Projects/P-T-001 X/Issues/T-004 Parse body.md';

void main() {
  goldens('frontmatter', (before, edit) async {
    var text = before;
    final order = (edit['order'] as List?)?.cast<String>() ?? const <String>[];
    for (final op in (edit['ops']! as List).cast<Map<String, Object?>>()) {
      final note = parseNote(path, text);
      final key = op['key']! as String;
      final r = switch (op['op']) {
        'set' => setField(note, key, op['value'], order: order),
        'add' => addListItem(note, key, op['value']! as String, order: order),
        'remove' => removeListItem(note, key, op['value']! as String),
        'delete' => removeField(note, key),
        _ => throw ArgumentError(op['op']),
      };
      if (r is TextRefused) return (text: null, refusal: r.problem.code);
      text = (r as TextOk).text;
    }
    return (text: text, refusal: null);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/projects/status_glyphs.dart';
import 'package:tickify_core/tickify_core.dart';

/// Each project and milestone status has a glyph; older names map to the nearest.
void main() {
  test('project statuses: the defaults have their own glyph, older names the nearest, others their own', () {
    expect(statusGlyphFor('Backlog'), 'Backlog');
    expect(statusGlyphFor('Planning'), 'Backlog');
    expect(statusGlyphFor('Scoping'), 'Todo');
    expect(statusGlyphFor('Active'), 'In Progress');
    expect(statusGlyphFor('Completed'), 'Done');
    expect(statusGlyphFor('Live'), 'Live');
    expect(statusGlyphFor('Custom'), 'Custom');
  });

  test('milestone statuses: Planned is the not-started ring, the rest the issue glyph of the same name', () {
    expect([for (final s in milestoneStatuses) milestoneGlyphFor(s)], ['Backlog', 'In Progress', 'Done', 'Canceled']);
  });
}

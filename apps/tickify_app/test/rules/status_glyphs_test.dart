import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/projects/status_glyphs.dart';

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

  test('milestone statuses: Planned (or none) is Backlog, the rest are issue statuses', () {
    expect(milestoneGlyphFor('Planned'), 'Backlog');
    expect(milestoneGlyphFor(null), 'Backlog');
    expect(milestoneGlyphFor('In Review'), 'In Review');
  });
}

import 'package:flutter/widgets.dart';

import '../issues/issue_query.dart';

/// What each view remembers for the session, so coming back finds it as it was: its filters and grouping, how far
/// it was scrolled, and which tab it showed. Keyed by a view key ("project:P-ORB-001", "triage:ORB").
class ViewMemory {
  /// Each issue list's query (filters, grouping, list or board).
  final queries = <String, IssueQuery>{};

  /// Each list's scroll offset.
  final scrollOffsets = <String, double>{};

  /// The tab each page last showed (a milestone's Overview or Issues).
  final pageTabs = <String, String>{};

  /// The Library folders shown open.
  var openLibraryFolders = <String>{};

  /// The teams shown open in the sidebar (their keys); null until the sidebar first decides.
  Set<String>? expandedTeams;

  /// Forgets everything.
  void clear() {
    queries.clear();
    scrollOffsets.clear();
    pageTabs.clear();
    openLibraryFolders = {};
    expandedTeams = null;
  }

  /// The scroll controller of the list on screen (for the scroll benchmark only).
  ScrollController? debugActiveScroll;
}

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

  /// Whether the combined Library shows the pods' and projects' libraries below the workspace's (a toggle in its
  /// header).
  var libraryShowsPods = true;

  /// Whether it shows the projects' libraries under their pods (a second toggle, beside that one).
  var libraryShowsProjects = false;

  /// The sections of the combined Library shown folded (each library's folder).
  final collapsedLibrarySections = <String>{};

  /// The pods shown open in the sidebar (their keys); null until the sidebar first decides.
  Set<String>? expandedPods;

  /// Forgets everything.
  void clear() {
    queries.clear();
    scrollOffsets.clear();
    pageTabs.clear();
    openLibraryFolders = {};
    collapsedLibrarySections.clear();
    libraryShowsPods = true;
    libraryShowsProjects = false;
    expandedPods = null;
  }

  /// The scroll controller of the list on screen (for the scroll benchmark only).
  ScrollController? debugActiveScroll;
}

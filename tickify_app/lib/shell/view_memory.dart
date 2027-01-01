import 'package:flutter/widgets.dart';

import '../issues/issue_query.dart';

/// What each view remembers for the session, so coming back finds it as it was: its filters and grouping, how far
/// it was scrolled, and which tab it showed. Keyed by a view key ("project:P-ORB-001", "issues:ORB").
class ViewMemory {
  /// Each issue list's query (filters, grouping, list or board).
  final queries = <String, IssueQuery>{};

  /// Each list's scroll offset.
  final scrollOffsets = <String, double>{};

  /// The tab each page last showed (a milestone's Overview or Issues).
  final pageTabs = <String, String>{};

  /// The Library folders shown open.
  var openLibraryFolders = <String>{};

  /// Whether the combined Library shows the pods' libraries below the workspace's: a preference (Settings ›
  /// Library, kept in `AppSettings`), mirrored here for the views that have no settings to ask.
  var libraryShowsPods = true;

  /// Whether it shows the projects' libraries under their pods; a preference too.
  var libraryShowsProjects = false;

  /// The sections of the combined Library shown folded (each library's folder).
  final collapsedLibrarySections = <String>{};

  /// Whether the workspace's Issues lists the pods' own issues below those in no pod: a preference (Settings ›
  /// Issues, kept in `AppSettings`), mirrored here as the Library's are.
  var issuesShowPods = true;

  /// Whether it lists the projects' issues with their pods'; a preference too.
  var issuesShowProjects = true;

  /// Whether the sidebar is folded away, leaving the page the whole window; a preference too.
  var sidebarCollapsed = false;

  /// The groups each issue list shows folded: a view key to its groups' keys.
  final collapsedGroups = <String, Set<String>>{};

  /// The pods shown open in the sidebar (their keys); null until the sidebar first decides.
  Set<String>? expandedPods;

  /// Forgets everything a view remembered (not the preferences mirrored here).
  void clear() {
    queries.clear();
    scrollOffsets.clear();
    pageTabs.clear();
    openLibraryFolders = {};
    collapsedLibrarySections.clear();
    collapsedGroups.clear();
    expandedPods = null;
  }

  /// The scroll controller of the list on screen (for the scroll benchmark only).
  ScrollController? debugActiveScroll;
}

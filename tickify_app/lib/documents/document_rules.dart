/// Rules about documents.
library;

import 'package:tickify_core/tickify_core.dart';

import '../shell/nav.dart';

/// The folder a new document goes to by default from [at]: the Library shown (or the library folder of the document
/// shown), the project's Library, else the pod's.
String? defaultDocumentFolder(Workspace ws, NavTarget at) {
  Pod? pod;
  switch (at) {
    case LibraryTarget(pod: null):
      return libraryFolder;
    case LibraryTarget(pod: final k?):
      pod = ws.pod(k);
    case DocTarget(:final path) when isLibraryPath(path):
      return path.substring(0, path.lastIndexOf('/'));
    case ProjectTarget(:final project) || MilestoneTarget(:final project):
      final p = ws.project(project);
      if (p != null) return projectLibrary(p);
    case PodProjectsTarget(pod: final k) || TriageTarget(pod: final k) || PodIssuesTarget(pod: final k):
      pod = ws.pod(k);
    case IssueTarget(:final issue):
      final i = ws.issue(issue);
      final p = i?.projectId == null ? null : ws.project(i!.projectId!);
      if (p != null) return projectLibrary(p);
      pod = i == null ? null : ws.pod(i.podKey);
    default:
  }
  pod ??= ws.pods.values.firstOrNull;
  return pod == null ? libraryFolder : podLibrary(pod);
}

/// The [StatusIcon] glyph (an issue status) that stands for a document status (F-34): a Draft is open, Approved done,
/// Rejected canceled; a pod's own statuses keep their name (In Review has its own; others get the accent ring).
String documentGlyphFor(String status) => switch (status) {
  'Draft' => 'Todo',
  'Approved' => 'Done',
  'Rejected' => 'Canceled',
  _ => status,
};

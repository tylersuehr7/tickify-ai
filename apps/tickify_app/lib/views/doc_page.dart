import 'package:flutter/widgets.dart';

import '../state/controller.dart';
import '../state/nav.dart';
import 'doc_editor.dart';

/// A note without a page of its own (a document under `Resources/`, a README): read it, or edit it as Markdown.
class DocPage extends StatelessWidget {
  /// Creates the page.
  const DocPage({super.key, required this.controller, required this.nav, required this.path});

  /// App state.
  final WorkspaceController controller;

  /// Navigation.
  final Nav nav;

  /// Workspace-relative path.
  final String path;

  @override
  Widget build(BuildContext context) => DocEditor(controller: controller, nav: nav, path: path);
}

import 'package:flutter/foundation.dart';

/// Which issues the user has picked: the one under the cursor ([current]), the set marked with X, Shift+X,
/// Shift+click or Cmd+A ([marked], which pickers then edit as one step, PRD UX-9), and the one whose title is being
/// edited inline. Rows are keyed by ID, so a selection survives reloads (PRD OB-4).
class IssueSelection extends ChangeNotifier {
  /// The issue under the cursor, if any.
  String? current;

  /// The issues marked for a bulk edit.
  final marked = <String>{};

  /// Where a Shift range starts.
  String? _anchor;

  /// The issue whose title is being edited inline (E), if any.
  final editingTitle = ValueNotifier<String?>(null);

  /// The optional section being added to an issue (Add section), before the file has it.
  final addingSection = ValueNotifier<({String issue, String section})?>(null);

  /// Puts the cursor on [id] (null clears it).
  void select(String? id) {
    current = id;
    notifyListeners();
  }

  /// Marks or unmarks [id], and makes it the anchor for ranges.
  void toggleMark(String id) {
    if (!marked.remove(id)) marked.add(id);
    _anchor = id;
    notifyListeners();
  }

  /// Marks from the anchor (or the cursor) to [to] in [ids], the view's order.
  void markRange(List<String> ids, String to) {
    final from = ids.indexOf(_anchor ?? current ?? to), end = ids.indexOf(to);
    if (end < 0) return;
    final a = from < 0 ? end : from;
    marked.addAll(ids.sublist(a < end ? a : end, (a < end ? end : a) + 1));
    _anchor ??= to;
    notifyListeners();
  }

  /// Marks every issue in [ids].
  void markAll(List<String> ids) {
    marked.addAll(ids);
    notifyListeners();
  }

  /// Forgets everything: the cursor, the marks and an inline title edit.
  void clear() {
    current = null;
    marked.clear();
    _anchor = null;
    editingTitle.value = null;
    addingSection.value = null;
    notifyListeners();
  }

  /// Unmarks everything.
  void clearMarks() {
    if (marked.isEmpty) return;
    marked.clear();
    _anchor = null;
    notifyListeners();
  }

  /// Drops the issues that are gone (after a reload or an external change) and follows the ones whose ID changed:
  /// [now] is the ID an issue has now ([issueIdNow]), null when it is gone.
  void keepOnly(String? Function(String id) now) {
    final before = marked.toSet(), cursor = current;
    final kept = {for (final id in marked) ?now(id)};
    marked
      ..clear()
      ..addAll(kept);
    if (current != null) current = now(current!);
    if (marked.length != before.length || !marked.containsAll(before) || cursor != current) notifyListeners();
  }

  @override
  void dispose() {
    editingTitle.dispose();
    addingSection.dispose();
    super.dispose();
  }
}

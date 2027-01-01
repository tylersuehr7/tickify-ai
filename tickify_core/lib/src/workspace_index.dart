part of 'workspace.dart';

/// Relationships derived from the issues (TDP §3.1 `index`).
final class Index {
  Index._(this._ws) {
    final byPath = {for (final i in _ws.issues.values) i.path: i};
    _byPath.addAll(byPath);
    for (final i in _ws.issues.values) {
      for (final raw in i.blockedBy) {
        final b = resolveIssue(raw);
        if (b != null) (_blocks[b.id] ??= []).add(i.id);
      }
      if (i.parent != null) {
        final p = resolveIssue(i.parent!);
        if (p != null) (_children[p.id] ??= []).add(i.id);
      }
    }
    for (final l in [..._blocks.values, ..._children.values]) {
      l.sort((a, b) => _byId(_ws.issues[a]!, _ws.issues[b]!));
    }
  }

  final Workspace _ws;
  final _byPath = <String, Issue>{};
  final _blocks = <String, List<String>>{};
  final _children = <String, List<String>>{};

  /// The issue a link (or bare ID) points to, in whichever pod it is (F-15: an ID is unique in the workspace):
  /// resolution by F-30 first, then by the ID before the first space. Null if neither finds one.
  Issue? resolveIssue(String raw) {
    final target = WikiLink.parse(raw)?.target ?? raw.trim();
    final r = _ws.resolver.resolve(target);
    if (r is Resolved) {
      final i = _byPath[r.path];
      if (i != null) return i;
    }
    return _ws.issues[target.split(' ').first];
  }

  /// IDs of the issues that [id] blocks, in ID order.
  List<String> blocks(String id) => _blocks[id] ?? const [];

  /// IDs of [id]'s children (issues whose `parent` is it), in ID order.
  List<String> children(String id) => _children[id] ?? const [];

  /// The issues that block [i] and resolve to an issue, in ID order.
  List<Issue> blockers(Issue i) => [for (final raw in i.blockedBy) ?resolveIssue(raw)]..sort(_byId);

  /// A project's issues in work order: by milestone number, then ID (TDP §5). With [milestone], only that milestone.
  List<Issue> workOrder(Project p, {String? milestone}) {
    final order = {for (final (k, m) in p.milestones.values.indexed) m.id: k};
    return _ws.issues.values
        .where((i) => i.projectId == p.id && (milestone == null || i.milestone == milestone))
        .toList()
      ..sort((a, b) {
        final ma = order[a.milestone] ?? 1 << 30, mb = order[b.milestone] ?? 1 << 30;
        return ma != mb ? ma.compareTo(mb) : a.number.compareTo(b.number);
      });
  }
}

int _byNumber(Issue a, Issue b) => a.number.compareTo(b.number);

/// By pod, then number: the order of issues that may be in different pods (an issue's blockers).
int _byId(Issue a, Issue b) => a.podKey == b.podKey ? a.number.compareTo(b.number) : a.podKey.compareTo(b.podKey);

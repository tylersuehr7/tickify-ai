/// Small helpers for lists.
library;

/// [list] with [item] moved up ([delta] -1) or down (+1), or unchanged at either end.
List<String> moveItem(List<String> list, String item, int delta) {
  final from = list.indexOf(item), to = from + delta;
  if (from < 0 || to < 0 || to >= list.length) return list;
  return [...list]
    ..removeAt(from)
    ..insert(to, item);
}

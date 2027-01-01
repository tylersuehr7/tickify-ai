/// The columns at the right of a Library's documents (the workspace's, a pod's, a project's): Status (a
/// button that changes it), Version, Created, Updated, and their headings.
library;

import 'package:flutter/widgets.dart';

import '../common/dates.dart';
import '../common/theme.dart';
import '../common/widgets.dart';
import '../documents/document_rules.dart';
import 'document_entries.dart';

/// The widths of the columns.
const documentStatusWidth = 112.0, documentVersionWidth = 64.0, documentDateWidth = 112.0;

/// Where the status button starts in its column; its icon sits a little further in (the button's own padding).
const _statusInset = ThemeTokens.s4;

/// The headings, as every list's ([ListColumnHeads]): [name] over the names (which start [nameStart] into a row), then
/// Status, Version, Created, Updated over
/// their columns.
class DocumentColumnHeads extends StatelessWidget {
  /// Creates the headings.
  const DocumentColumnHeads({super.key, required this.name, required this.nameStart});

  /// The first column's heading (Name, Document).
  final String name;

  /// How far in the names start.
  final double nameStart;

  @override
  Widget build(BuildContext context) {
    final style = ListColumnHeads.styleOf(context);
    Widget right(String label, double width) => SizedBox(
      width: width,
      child: Text(label, style: style, textAlign: TextAlign.right, maxLines: 1, softWrap: false),
    );
    // Over the rows, which sit inside the list's padding (s4) and their own (s4).
    return ListColumnHeads(
      padding: EdgeInsets.only(left: ThemeTokens.s4 + nameStart, right: ThemeTokens.s4 + ThemeTokens.s4),
      children: [
        Expanded(child: Text(name, style: style)),
        SizedBox(
          width: documentStatusWidth,
          // Over the status's icon, inside its button.
          child: Padding(
            padding: const EdgeInsets.only(left: _statusInset + ThemeTokens.s2 + 1),
            child: Text('Status', style: style, maxLines: 1, softWrap: false),
          ),
        ),
        right('Version', documentVersionWidth),
        right('Created', documentDateWidth),
        right('Updated', documentDateWidth),
      ],
    );
  }
}

/// One row's cells: [doc]'s status (a button; [onStatus] picks another), version and dates, keyed
/// `<keyPrefix>status-<path>`, `…version-`, `…created-`, `…updated-`. Without [doc] (a folder) they are empty.
class DocumentColumns extends StatelessWidget {
  /// Creates the cells.
  const DocumentColumns({
    super.key,
    required this.path,
    required this.doc,
    required this.now,
    required this.onStatus,
    this.keyPrefix = '',
  });

  /// The row's path, for the keys.
  final String path;

  /// The document; null for a folder.
  final DocEntry? doc;

  /// Now, for relative dates.
  final DateTime now;

  /// Picks the status; null when it can't change here.
  final VoidCallback? onStatus;

  /// Before each cell's key (`library-`).
  final String keyPrefix;

  @override
  Widget build(BuildContext context) {
    final d = doc;
    String? date(String? Function() text) => d == null ? '' : (text() ?? '—');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: documentStatusWidth,
          child: Padding(
            padding: const EdgeInsets.only(left: _statusInset),
            child: Align(
              alignment: Alignment.centerLeft,
              child: d?.status == null
                  ? null
                  : StatusButton(
                      key: ValueKey('${keyPrefix}status-$path'),
                      status: d!.status!,
                      glyph: documentGlyphFor(d.status!),
                      semanticLabel: 'Status: ${d.status}${d.isFinal ? ', final, so read-only' : ''}',
                      onTap: onStatus,
                    ),
            ),
          ),
        ),
        _Cell(
          key: ValueKey('${keyPrefix}version-$path'),
          text: d == null ? '' : d.version,
          width: documentVersionWidth,
        ),
        _Cell(key: ValueKey('${keyPrefix}created-$path'), text: date(() => shortDate(d!.created, now))),
        _Cell(key: ValueKey('${keyPrefix}updated-$path'), text: date(() => relativeDate(d!.updated, now))),
      ],
    );
  }
}

/// A value in a column (a version, a date), right-aligned.
class _Cell extends StatelessWidget {
  const _Cell({super.key, required this.text, this.width = documentDateWidth});
  final String? text;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return SizedBox(
      width: width,
      child: Text(
        text ?? '—',
        textAlign: TextAlign.right,
        maxLines: 1,
        style: t.small.copyWith(color: t.textDim, fontFeatures: const [FontFeature.tabularFigures()]),
      ),
    );
  }
}

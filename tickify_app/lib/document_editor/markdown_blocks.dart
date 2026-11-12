/// Markdown source as blocks, for editing a rendered document one block at a time. Pure Dart: no Flutter.
///
/// A block is a run of lines with no blank line in it (a blank line inside a fenced code block does not count). What
/// follows a block up to the next block's first character is its [MdBlock.gap]. Joining the pieces back reproduces
/// the source byte for byte, so blocks that were not edited never change on disk.
library;

/// One block: its [text] (lines joined with `\n`, no trailing newline) and the [gap] after it (the line break and any
/// blank lines up to the next block; at the end of the document, whatever trailing whitespace the body had).
class MdBlock {
  /// Creates a block.
  const MdBlock(this.text, this.gap);

  /// The block's Markdown.
  final String text;

  /// The whitespace after it.
  final String gap;

  /// A copy with other fields.
  MdBlock copyWith({String? text, String? gap}) => MdBlock(text ?? this.text, gap ?? this.gap);

  @override
  String toString() => 'MdBlock(${text.replaceAll('\n', r'\n')}|${gap.replaceAll('\n', r'\n')})';
}

/// A document: [lead] (blank lines before the first block) and its [blocks].
class MdDoc {
  /// Creates a document.
  const MdDoc(this.lead, this.blocks);

  /// Whitespace before the first block.
  final String lead;

  /// The blocks, in order.
  final List<MdBlock> blocks;

  /// The source these blocks came from (or the edited source).
  String join() {
    final b = StringBuffer(lead);
    for (final k in blocks) {
      b
        ..write(k.text)
        ..write(k.gap);
    }
    return b.toString();
  }

  /// This document with block [index] replaced by [pieces].
  MdDoc replace(int index, List<MdBlock> pieces) =>
      MdDoc(lead, [...blocks.sublist(0, index), ...pieces, ...blocks.sublist(index + 1)]);

  /// This document with block [index] removed; the one before it takes over its gap when it is the last.
  MdDoc remove(int index) => removeRange(index, index);

  /// This document without blocks [start] to [end] (inclusive). When they were the last ones, the block before them
  /// takes over the document's closing whitespace.
  MdDoc removeRange(int start, int end) {
    final out = [...blocks]..removeRange(start, end + 1);
    if (end == blocks.length - 1 && out.isNotEmpty) out[out.length - 1] = out.last.copyWith(gap: blocks[end].gap);
    return MdDoc(lead, out);
  }

  /// The Markdown of blocks [start] to [end] (inclusive), with the blank lines between them: what copying them gives.
  String textOf(int start, int end) {
    final b = StringBuffer();
    for (var k = start; k <= end; k++) {
      b.write(blocks[k].text);
      if (k < end) b.write(blocks[k].gap);
    }
    return b.toString();
  }

  /// This document with [texts] as new blocks after block [index] (-1: before the first). Each is followed by a
  /// blank line; the last one takes over the gap that followed block [index], so the document's end stays as it was.
  MdDoc insertAfter(int index, List<String> texts) {
    if (texts.isEmpty) return this;
    final out = [...blocks];
    final String closing;
    if (index >= 0) {
      closing = out[index].gap;
      out[index] = out[index].copyWith(gap: _separator(out[index].gap));
    } else {
      closing = '\n\n';
    }
    final added = [
      for (final (k, t) in texts.indexed) MdBlock(t, k == texts.length - 1 ? (index >= 0 ? closing : '\n\n') : '\n\n'),
    ];
    if (index < 0 && out.isEmpty) added[added.length - 1] = added.last.copyWith(gap: '');
    out.insertAll(index + 1, added);
    return MdDoc(lead, out);
  }

  /// This document with blocks [start] to [end] moved so the first of them is at [to] (an index in the document
  /// without them). The gaps stay where they are: the spacing of the document does not move with the blocks.
  MdDoc moveRange(int start, int end, int to) {
    final texts = [for (final b in blocks) b.text];
    final moving = texts.sublist(start, end + 1);
    texts.removeRange(start, end + 1);
    texts.insertAll(to.clamp(0, texts.length), moving);
    return MdDoc(lead, [for (final (k, b) in blocks.indexed) b.copyWith(text: texts[k])]);
  }
}

/// A gap that leaves a blank line: [gap] itself when it has one, else a blank line.
String _separator(String gap) => '\n'.allMatches(gap).length >= 2 ? gap : '\n\n';

bool _blank(String line) => line.trim().isEmpty;

final _open = RegExp(r'^ {0,3}(`{3,}|~{3,})');

/// Splits [body] (with `\n` line endings) into blocks.
MdDoc splitBlocks(String body) {
  final raw = body.split('\n');
  final n = raw.length;
  String term(int k) => k < n - 1 ? '\n' : '';
  var k = 0;
  final lead = StringBuffer();
  while (k < n && _blank(raw[k])) {
    lead.write(raw[k] + term(k));
    k++;
  }
  final blocks = <MdBlock>[];
  while (k < n) {
    final lines = <String>[];
    String? fence; // the opening marker while inside a fenced code block
    while (k < n) {
      final line = raw[k];
      if (fence == null) {
        if (_blank(line)) break;
        final m = _open.firstMatch(line);
        if (m != null) fence = m[1];
      } else {
        final t = line.trim();
        if (t.length >= fence.length &&
            t.startsWith(fence[0] * fence.length) &&
            t.split('').every((c) => c == fence![0])) {
          fence = null;
        }
      }
      lines.add(line);
      k++;
    }
    final gap = StringBuffer(term(k - 1));
    while (k < n && _blank(raw[k])) {
      gap.write(raw[k] + term(k));
      k++;
    }
    blocks.add(MdBlock(lines.join('\n'), gap.toString()));
  }
  return MdDoc(lead.toString(), blocks);
}

/// A piece of an edited block: its [block] and where its text starts within the edited text.
typedef MdPiece = ({MdBlock block, int start});

int _newlines(String s) => '\n'.allMatches(s).length;

/// What block text [text] becomes after an edit: one piece when it holds no blank line (kept exactly as typed, stray
/// newlines included), else one piece per block, with an empty piece last when it ends in a blank line and an empty
/// piece first when it starts with one. The last piece takes [gap] (the edited block's own).
List<MdPiece> splitEdited(String text, String gap) {
  final doc = splitBlocks(text);
  final splits =
      doc.blocks.length > 1 ||
      _newlines(doc.lead) >= 2 ||
      (doc.blocks.isNotEmpty && _newlines(doc.blocks.last.gap) >= 2);
  if (!splits) return [(block: MdBlock(text, gap), start: 0)];
  final out = <MdPiece>[];
  var offset = 0;
  if (_newlines(doc.lead) >= 2) out.add((block: MdBlock('', doc.lead), start: 0));
  offset += doc.lead.length;
  for (final b in doc.blocks) {
    out.add((block: b, start: offset));
    offset += b.text.length + b.gap.length;
  }
  if (doc.blocks.isNotEmpty && _newlines(doc.blocks.last.gap) >= 2) {
    out.add((block: const MdBlock('', ''), start: text.length));
  }
  // The last piece closes the edited block's slot.
  out[out.length - 1] = (block: out.last.block.copyWith(gap: gap), start: out.last.start);
  return out;
}

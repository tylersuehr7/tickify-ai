/// The `/` menu's commands: what each one is called, how it is found, and what it does to the block.
library;

import '../common/fuzzy.dart';
import 'editing_rules.dart';

/// One `/` command. [action] is null for [image], which asks for a file first.
class SlashCommand {
  /// Creates a command.
  const SlashCommand(this.id, this.label, this.action, {this.hint = '', this.keywords = ''});

  /// Its key (`slash-<id>` in the menu).
  final String id;

  /// What the menu says.
  final String label;

  /// The Markdown it stands for, shown on the right (`#`, `-`, `[ ]`).
  final String hint;

  /// Other words that find it (`h1` finds Heading 1).
  final String keywords;

  /// What it does.
  final SlashAction? action;

  /// The command that inserts an image (from a file).
  static const image = 'image';
}

/// What a new diagram starts as: a two-step flowchart to change.
const _diagramStarter = '```mermaid\nflowchart TD\n  A[Start] --> B[Finish]\n```';

/// Every command; [boardPath] (a project's README) adds one that embeds that project's issues (when the document is in
/// a project).
List<SlashCommand> slashCommands({String? boardPath}) => [
  const SlashCommand('text', 'Text', LinePrefix(''), keywords: 'paragraph plain'),
  const SlashCommand('h1', 'Heading 1', LinePrefix('# '), hint: '#', keywords: 'h1 title'),
  const SlashCommand('h2', 'Heading 2', LinePrefix('## '), hint: '##', keywords: 'h2 subtitle'),
  const SlashCommand('h3', 'Heading 3', LinePrefix('### '), hint: '###', keywords: 'h3'),
  const SlashCommand('bullet', 'Bulleted list', LinePrefix('- '), hint: '-', keywords: 'ul unordered'),
  const SlashCommand('numbered', 'Numbered list', LinePrefix('1. '), hint: '1.', keywords: 'ol ordered'),
  const SlashCommand('task', 'Task', LinePrefix('- [ ] '), hint: '[ ]', keywords: 'todo checkbox check'),
  const SlashCommand('quote', 'Quote', LinePrefix('> '), hint: '>', keywords: 'blockquote'),
  const SlashCommand('code', 'Code block', InsertBlock('```\n\n```', 4), hint: '```', keywords: 'snippet pre'),
  const SlashCommand(
    'table',
    'Table',
    InsertBlock('| Column | Column |\n| --- | --- |\n|  |  |', 2),
    hint: '|',
    keywords: 'grid',
  ),
  SlashCommand(
    'diagram',
    'Mermaid diagram',
    InsertBlock(_diagramStarter, _diagramStarter.lastIndexOf('\n```')),
    hint: '```mermaid',
    keywords: 'flowchart chart sequence graph architecture',
  ),
  const SlashCommand(
    'divider',
    'Divider',
    InsertBlock('---', 3, thenParagraph: true),
    hint: '---',
    keywords: 'hr rule',
  ),
  const SlashCommand('link', 'Link to a page', InsertText('[[]]', 2), hint: '[[', keywords: 'wikilink mention issue'),
  const SlashCommand(SlashCommand.image, 'Image', null, keywords: 'picture photo attachment'),
  if (boardPath != null)
    SlashCommand(
      'board',
      'Project issues',
      InsertBlock('![[$boardPath]]', boardPath.length + 5),
      keywords: 'embed issues',
    ),
];

/// The commands that match [query], best first; all of them, in order, for an empty query.
List<SlashCommand> matchCommands(List<SlashCommand> commands, String query) {
  if (query.trim().isEmpty) return commands;
  final scored = [
    for (final (k, c) in commands.indexed)
      if (fuzzyScore(query, '${c.label} ${c.keywords}') case final s?) (s, k, c),
  ]..sort((a, b) => a.$1 != b.$1 ? b.$1.compareTo(a.$1) : a.$2.compareTo(b.$2));
  return [for (final (_, _, c) in scored) c];
}

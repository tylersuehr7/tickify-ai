import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

void main() {
  group('the guide for agents (F-39)', () {
    test('a new file: the block, then a section that is the owner\'s', () {
      final text = withAgentGuide(null);
      expect(text, startsWith('<!-- tickify:guide v$agentGuideVersion'));
      expect(agentGuideVersionIn(text), agentGuideVersion);
      expect(text, contains('<!-- /tickify:guide -->\n\n## House rules\n'));
      expect(withAgentGuide('  \n'), text);
      expect(withAgentGuide(text), text, reason: 'writing it again changes nothing');
    });

    test('an older block is replaced; what is outside it is left exactly as it was', () {
      const mine = '\n\n## House rules\n\n- "Pull in" means do the work.\n';
      final text = withAgentGuide('Before.\n<!-- tickify:guide v0 -->\nold\n<!-- /tickify:guide -->$mine');
      expect(text, 'Before.\n${agentGuideBlock()}$mine');
      expect(text, isNot(contains('old\n')));
    });

    test('a guide written by hand keeps its text, below the block', () {
      expect(withAgentGuide('# Our rules\n\nBe kind.\n'), '${agentGuideBlock()}\n\n# Our rules\n\nBe kind.\n');
      expect(agentGuideVersionIn('# Our rules\n'), isNull);
    });

    test('the block holds no links (the workspace would have to resolve them) and names every command it uses', () {
      final block = agentGuideBlock();
      expect(RegExp(r'\[\[').hasMatch(block), isFalse);
      for (final command in ['list', 'next', 'show', 'claim', 'release', 'set', 'check', 'log', 'new', 'section']) {
        expect(block, contains('tickify $command'), reason: command);
      }
    });
  });
}

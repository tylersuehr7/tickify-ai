import 'dart:io';

import 'package:test/test.dart';
import 'package:tickify_core/tickify_core.dart';

/// Converting format 1 to format 2 (format/CHANGELOG.md). The conversion of `fixtures/vault-v1` is the golden
/// `fixtures/vault-v2`: UPDATE_GOLDENS=1 rewrites it, for review against format/v2.md.
void main() {
  final fixtures = '${Directory.current.path}/../fixtures';
  final now = DateTime(2026, 11, 19, 9, 30, 5);

  Map<String, String> read(String root) => {
    for (final f in Directory(root).listSync(recursive: true).whereType<File>())
      f.path.substring(root.length + 1): f.readAsStringSync(),
  };

  Migration convert(Map<String, String> files) {
    final seen = {
      for (final e in files.entries)
        if (!isExcludedPath(e.key)) e.key: e.value,
    };
    return migrateV1ToV2(
      {
        for (final e in seen.entries)
          if (e.key.endsWith('.md')) e.key: e.value,
      },
      seen.keys.where((p) => !p.endsWith('.md')),
      now: now,
      ignored: files.keys.where(isExcludedPath),
    );
  }

  test('vault-v1 converts to vault-v2 (golden)', () {
    final v1 = read('$fixtures/vault-v1');
    final m = convert(v1);
    final after = m.applyTo(v1);
    final dir = Directory('$fixtures/vault-v2');
    if (Platform.environment['UPDATE_GOLDENS'] == '1') {
      if (dir.existsSync()) dir.deleteSync(recursive: true);
      after.forEach(
        (path, text) => File('${dir.path}/$path')
          ..createSync(recursive: true)
          ..writeAsStringSync(text),
      );
      File('$fixtures/vault-v2-report.txt').writeAsStringSync('${m.report.join('\n')}\n');
    }
    expect(after, read(dir.path));
    expect('${m.report.join('\n')}\n', File('$fixtures/vault-v2-report.txt').readAsStringSync());
  });

  const readme = '---\ntype: workspace\nformat: 1\n---\n';
  String team(String key, {String statuses = 'statuses:\n  - Todo\n  - Done\n'}) =>
      '---\ntype: team\nkey: $key\nname: $key team\nformat: 1\n${statuses}members:\n  - Tyler\n---\n\n# $key\n';
  String issue(String id, {String extra = ''}) =>
      '---\nid: $id\ntitle: "T"\ntype: issue\nstatus: Todo\n$extra---\n\n# $id T\n';

  test('a pod: Pods/<ID>, type and id, format 2, and the required statuses it lacked', () {
    final m = convert({'README.md': readme, 'Orbit Crew/README.md': team('ORB')});
    expect(m.moves, {'Orbit Crew/README.md': 'Pods/ORB/README.md'});
    expect(
      m.texts['Pods/ORB/README.md'],
      '---\ntype: pod\nid: ORB\nname: ORB team\nformat: 2\nstatuses:\n  - Triage\n  - Todo\n  - Done\n  - Canceled\n'
      'members:\n  - Tyler\n---\n\n# ORB\n',
    );
    expect(m.texts['README.md'], '---\ntype: workspace\nformat: 2\n---\n');
    expect(m.report, [
      'AGENTS.md added: how agents work in this workspace',
      'Pods/ORB/README.md: added the Triage, Canceled statuses',
    ]);
    expect(agentGuideVersionIn(m.texts['AGENTS.md']!), agentGuideVersion);
  });

  test('issues and milestones are named by their IDs; links lose their titles', () {
    const p = 'Orbit/Projects/P-ORB-001 Engine';
    final m = convert({
      'README.md': readme,
      'Orbit/README.md': team('ORB'),
      '$p/README.md': '---\ntype: project\nid: P-ORB-001\ntitle: Engine\nteam: ORB\n---\n',
      '$p/Milestones/M1 First cut.md':
          '---\nid: M1\ntitle: "M1 First cut"\nstatus: Planned\n---\n\n# M1 First cut\n\n'
          '## Goal\nShip.\n\n## Issues\n![[$p/Board.base#M1]]\n\n## Summary\n',
      '$p/Issues/ORB-001 Epic.md': issue('ORB-001'),
      '$p/Issues/ORB-002 Do it.md':
          '${issue('ORB-002', extra: 'parent: "[[ORB-001 Epic]]"\nblocked_by:\n  - "[[ORB-003 Gone title]]"\n')}\n'
          '**Milestone:** [[$p/Milestones/M1 First cut|M1 First cut]] · **Priority:** Medium · **Parent:** [[ORB-001 Epic]]\n\n'
          'See [[$p/README|P-ORB-001 Engine]], [[Orbit/README]], [[ORB-001 Epic|the epic]] and ![[$p/Board.base#M1]].\n',
      'Orbit/Triage/ORB-003 Later.md': issue('ORB-003'),
      '$p/Board.base': 'views: []\n',
    });
    expect(m.moves, {
      '$p/Board.base': '.trash/2026-11-19 093005 P-ORB-001 Board.base',
      'Orbit/README.md': 'Pods/ORB/README.md',
      '$p/README.md': 'Pods/ORB/Projects/P-ORB-001/README.md',
      '$p/Milestones/M1 First cut.md': 'Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M1.md',
      '$p/Issues/ORB-001 Epic.md': 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-001.md',
      '$p/Issues/ORB-002 Do it.md': 'Pods/ORB/Projects/P-ORB-001/Issues/ORB-002.md',
      'Orbit/Triage/ORB-003 Later.md': 'Pods/ORB/Issues/ORB-003.md',
    });
    expect(
      m.texts['Pods/ORB/Projects/P-ORB-001/Milestones/P-ORB-001-M1.md'],
      '---\nid: M1\nproject: P-ORB-001\ntitle: "First cut"\n---\n\n# M1 First cut\n\n'
      '## Description\nShip.\n\n## Additional notes\n',
    );
    final two = m.texts['Pods/ORB/Projects/P-ORB-001/Issues/ORB-002.md']!;
    expect(two, contains('parent: "[[ORB-001]]"\nblocked_by:\n  - "[[ORB-003]]"\n'));
    expect(two, contains('**Milestone:** [[P-ORB-001-M1|M1]] · **Priority:** Medium · **Parent:** [[ORB-001]]\n'));
    expect(
      two,
      contains(
        'See [[Pods/ORB/Projects/P-ORB-001/README|P-ORB-001]], [[Pods/ORB/README|ORB]], [[ORB-001|the epic]] '
        'and ![[P-ORB-001-M1]].\n',
      ),
    );
    expect(m.texts['Pods/ORB/Projects/P-ORB-001/README.md'], contains('\npod: ORB\n'));
    expect(m.report, contains('ORB-003 was in Triage/ with status Todo: it is no longer in Triage'));
  });

  test('libraries, Resources and loose project files become Library; media goes to one Media/, links by name', () {
    const p = 'Orbit/Projects/P-ORB-001 Engine';
    final files = {
      'README.md': readme,
      'Orbit/README.md': team('ORB'),
      '$p/README.md': '---\ntype: project\nid: P-ORB-001\ntitle: Engine\nteam: ORB\n---\n',
      '_Library/Notes.md': '# Notes\n\n![[_Library/pics/a.png|300]] [[Orbit/Resources/Plan]] [[Loose]]\n',
      '_Library/pics/a.png': 'A',
      'Orbit/_Library/Plan.md': '# Plan\n',
      'Orbit/Resources/Plan.md': '# Old plan\n',
      'Orbit/Resources/a.png': 'B',
      '$p/Loose.md': '# Loose\n',
      '$p/Board.base': 'views: []\n',
      'notes.txt': 'left alone',
    };
    final m = convert(files);
    expect(m.moves, {
      'Orbit/README.md': 'Pods/ORB/README.md',
      '$p/README.md': 'Pods/ORB/Projects/P-ORB-001/README.md',
      '_Library/Notes.md': 'Library/Notes.md',
      '_Library/pics/a.png': 'Media/a 2.png',
      'Orbit/_Library/Plan.md': 'Pods/ORB/Library/Plan.md',
      'Orbit/Resources/Plan.md': 'Pods/ORB/Library/Plan 2.md',
      'Orbit/Resources/a.png': 'Media/a.png',
      '$p/Loose.md': 'Pods/ORB/Projects/P-ORB-001/Library/Loose.md',
      '$p/Board.base': '.trash/2026-11-19 093005 P-ORB-001 Board.base',
    });
    expect(m.texts['Library/Notes.md'], '# Notes\n\n![[a 2.png|300]] [[Pods/ORB/Library/Plan 2]] [[Loose]]\n');
    expect(m.applyTo(files)['notes.txt'], 'left alone');
  });

  test('templates: one issue template with every property, the first pod\'s bodies, the rest in the trash', () {
    const a = 'Alpha/Projects/P-AAA-001 One', b = 'Beta/Projects/P-BBB-001 Two';
    String tpl(String extra) => '---\nid: X-000\ntitle: ""\n${extra}created: YYYY-MM-DD\n---\n\n# X-000 Title\n';
    final files = {
      'README.md': readme,
      'Alpha/README.md': team('AAA'),
      'Beta/README.md': team('BBB'),
      '$a/README.md': '---\ntype: project\nid: P-AAA-001\ntitle: One\nteam: AAA\n---\n',
      '$b/README.md': '---\ntype: project\nid: P-BBB-001\ntitle: Two\nteam: BBB\n---\n',
      '$a/Templates/Issue.md': tpl('risk: ""\n'),
      '$b/Templates/Issue.md': tpl('reviewers: []\nestimate:\nschema:\n  estimate: number\n'),
      'Beta/Templates/Project.md': '# {{title}}\n\nFor {{team}}.\n',
      'Alpha/Templates/Documents/Spec.md': '# {{title}}\n',
      'Beta/Templates/Documents/Spec.md': '# {{title}} (beta)\n',
      'Beta/Templates/Recurring/Weekly.md': '---\nrecurs: weekly on Mon\n---\n',
    };
    final m = convert(files);
    expect(m.moves['$a/Templates/Issue.md'], '.templates/Issue.md');
    expect(m.moves['$b/Templates/Issue.md'], '.trash/2026-11-19 093005 P-BBB-001 Issue.md');
    expect(
      m.texts['.templates/Issue.md'],
      '---\nid: X-000\ntitle: ""\nrisk: ""\nreviewers: []\nestimate:\nschema:\n  estimate: number\n'
      'created: YYYY-MM-DD\n---\n\n# X-000 Title\n',
    );
    expect(m.moves['Beta/Templates/Project.md'], '.templates/Project.md');
    expect(m.texts['.templates/Project.md'], '# {{title}}\n\nFor {{pod}}.\n');
    expect(m.moves['Alpha/Templates/Documents/Spec.md'], '.templates/Documents/Spec.md');
    expect(m.moves['Beta/Templates/Documents/Spec.md'], '.templates/Documents/Spec (BBB).md');
    expect(m.moves['Beta/Templates/Recurring/Weekly.md'], '.trash/2026-11-19 093005 BBB Weekly.md');
    // A property two templates type differently has no single answer.
    files['$b/Templates/Issue.md'] = tpl('risk: []\n');
    expect(
      () => convert(files),
      throwsA(isA<MigrationError>().having((e) => e.message, 'message', contains('"risk"'))),
    );
  });

  test('only a format 1 workspace converts', () {
    expect(() => convert({'README.md': '---\ntype: workspace\nformat: 2\n---\n'}), throwsA(isA<MigrationError>()));
    expect(() => convert({'Orbit/README.md': team('ORB')}), throwsA(isA<MigrationError>()));
  });
}

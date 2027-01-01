import 'package:flutter_test/flutter_test.dart';
import 'package:tickify_app/shell/nav.dart';

/// Tabs (TIC-001): each one a place of its own, with its own way back.
void main() {
  test('one tab at first; a new one opens beside the current, showing the same page, and is where you are', () {
    final nav = Nav()..go(const PodIssuesTarget('ORB'));
    expect(nav.tabs, [const PodIssuesTarget('ORB')]);
    var notified = 0;
    nav.addListener(() => notified++);
    nav.newTab();
    expect(nav.tabs, [const PodIssuesTarget('ORB'), const PodIssuesTarget('ORB')]);
    expect(nav.activeTab, 1);
    expect(notified, 1);
    nav.go(const IssueTarget('ORB-007'));
    expect(nav.tabs, [const PodIssuesTarget('ORB'), const IssueTarget('ORB-007')]);
    expect(nav.current, const IssueTarget('ORB-007'));
  });

  test('each tab has its own back and forward', () {
    final nav = Nav()
      ..go(const PodIssuesTarget('ORB'))
      ..go(const IssueTarget('ORB-001'));
    nav.newTab(target: const AgentsTarget());
    expect((nav.canGoBack, nav.canGoForward), (false, false)); // a new tab has been nowhere
    nav.go(const SettingsTarget());
    nav.back();
    expect(nav.current, const AgentsTarget());
    expect(nav.canGoForward, isTrue);
    nav.selectTab(0);
    expect(nav.current, const IssueTarget('ORB-001'));
    expect((nav.canGoBack, nav.canGoForward), (true, false));
    nav.back();
    expect(nav.current, const PodIssuesTarget('ORB'));
    nav.selectTab(1);
    expect(nav.current, const AgentsTarget()); // untouched by the other tab's back
  });

  test('tabs opened in the background go at the end, in the order they were opened, and leave you where you are', () {
    final nav = Nav()..go(const PodIssuesTarget('ORB'));
    nav.newTab(target: const IssueTarget('ORB-001'), activate: false);
    nav.newTab(target: const IssueTarget('ORB-002'), activate: false);
    expect(nav.activeTab, 0);
    expect(nav.tabs, [const PodIssuesTarget('ORB'), const IssueTarget('ORB-001'), const IssueTarget('ORB-002')]);
  });

  test('closing: the tab that takes its place is shown (the one before, at the end); the last tab stays', () {
    final nav = Nav();
    nav.newTab(target: const AgentsTarget());
    nav.newTab(target: const SettingsTarget());
    expect(nav.activeTab, 2);
    nav.closeTab(2);
    expect((nav.activeTab, nav.current), (1, const AgentsTarget()));
    nav.selectTab(0);
    nav.closeTab(0);
    expect(nav.activeTab, 0);
    expect(nav.tabs, [const AgentsTarget()]);
    nav.closeTab(0);
    expect(nav.tabs, [const AgentsTarget()]);
    // Closing a tab before the current one keeps the current one shown.
    nav.newTab(target: const SettingsTarget());
    nav.newTab(target: const ProblemsTarget());
    nav.closeTab(0);
    expect((nav.activeTab, nav.current), (1, const ProblemsTarget()));
  });

  test('next and previous go round; a tab keeps its identity when others close', () {
    final nav = Nav();
    nav.newTab(target: const AgentsTarget());
    nav.newTab(target: const SettingsTarget());
    final settings = nav.tabId(2);
    nav.cycleTab(1);
    expect(nav.activeTab, 0);
    nav.cycleTab(-1);
    expect(nav.activeTab, 2);
    nav.closeTab(0);
    expect(nav.tabId(1), settings);
    expect(nav.activeTabId, settings);
  });

  test('a click that asks for a new tab: the next place opens in one, behind, once', () {
    final nav = Nav()..go(const PodIssuesTarget('ORB'));
    nav.opensInNewTab = true;
    nav.go(const IssueTarget('ORB-007'));
    expect(nav.current, const PodIssuesTarget('ORB'));
    expect(nav.tabs, [const PodIssuesTarget('ORB'), const IssueTarget('ORB-007')]);
    expect(nav.opensInNewTab, isFalse);
    nav.go(const IssueTarget('ORB-008'));
    expect(nav.tabs, [const IssueTarget('ORB-008'), const IssueTarget('ORB-007')]);
    // A project opens on the tab asked for, in the new tab too.
    nav.opensInNewTab = true;
    nav.openProject('P-ORB-001');
    expect(nav.tabs.last, const ProjectTarget('P-ORB-001'));
    expect(nav.activeTab, 0);
  });

  test('reset leaves one tab at Home; moved notes are followed in every tab', () {
    final nav = Nav()..go(const DocTarget('Library/A.md'));
    nav.newTab(target: const DocTarget('Library/A.md'));
    nav.go(const AgentsTarget());
    nav.followMoves({'Library/A.md': 'Library/B.md'});
    expect(nav.tabs.first, const DocTarget('Library/B.md'));
    nav.back();
    expect(nav.current, const DocTarget('Library/B.md'));
    nav.reset();
    expect(nav.tabs, [const WorkspaceTarget()]);
    expect((nav.activeTab, nav.canGoBack), (0, false));
  });
}

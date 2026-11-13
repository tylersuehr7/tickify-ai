// The About section: the app, its version, the workspace, and the studio's mark at the foot.
part of 'settings_page.dart';

class _About extends StatelessWidget {
  const _About({required this.repository});
  final WorkspaceRepository repository;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final ws = repository.workspace;
    Widget row(String label, String value, {bool mono = false}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: ThemeTokens.s2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 140, child: Text(label, style: t.dim)),
          Expanded(child: Text(value, style: mono ? t.mono : t.body)),
        ],
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [t.accent, Color.lerp(t.accent, const Color(0xFF000000), .35)!],
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: const Text(
                '✓',
                style: TextStyle(color: Color(0xFFFFFFFF), fontSize: 20, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: ThemeTokens.s4),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('TickifyAI', style: t.heading.copyWith(fontSize: 16)),
                Text('An offline tracker whose database is your Markdown.', style: t.small),
              ],
            ),
          ],
        ),
        const SizedBox(height: ThemeTokens.s4),
        // From pubspec.yaml (bundled), so it is the same on every platform.
        _Version(
          row: row,
          // Five clicks on the version: the finishes (the app's one secret).
          onFound: () {
            final settings = AppSettingsScope.of(context);
            if (settings == null || settings.finishesUnlocked) return;
            settings.unlockFinishes();
            repository.notice.value = const Notice('Turn it up: three finishes are now in Appearance');
          },
        ),
        row(
          'Workspace format',
          '$formatVersion${ws?.info.format == null ? '' : ' (this workspace: ${ws!.info.format})'}',
          mono: true,
        ),
        if (repository.root != null) row('Workspace', repository.root!, mono: true),
        const SizedBox(height: ThemeTokens.s3),
        Row(
          children: [
            TButton(
              'Install Command Line Tool',
              onPressed: () => repository.notice.value = Notice(describeInstall(installCli(bundled: bundledCli()))),
            ),
          ],
        ),
      ],
    );
  }
}

/// The version and build rows, filled in once the bundled pubspec.yaml is read.
class _Version extends StatefulWidget {
  const _Version({required this.row, required this.onFound});
  final Widget Function(String label, String value, {bool mono}) row;
  final VoidCallback onFound;

  @override
  State<_Version> createState() => _VersionState();
}

class _VersionState extends State<_Version> {
  var _v = appVersionNow;
  final _clicks = <DateTime>[];

  void _click() {
    final now = DateTime.now();
    _clicks
      ..add(now)
      ..removeWhere((c) => now.difference(c) > const Duration(seconds: 3));
    if (_clicks.length >= 5) {
      _clicks.clear();
      widget.onFound();
    }
  }

  @override
  void initState() {
    super.initState();
    if (_v == null) {
      appVersion().then((v) {
        if (mounted && v != null) setState(() => _v = v);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final v = _v;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        GestureDetector(
          key: const ValueKey('version'),
          behavior: HitTestBehavior.opaque,
          onTap: _click,
          child: widget.row('Version', v == null ? '–' : '${v.version} (${v.build})', mono: true),
        ),
      ],
    );
  }
}

/// The studio's mark at the foot of Settings: quiet, centred, in its own colour.
class _MadeBy extends StatelessWidget {
  const _MadeBy();

  @override
  Widget build(BuildContext context) {
    return Column(
      key: const ValueKey('made-by'),
      children: [const Opacity(opacity: .92, child: FlatSvgImage('assets/suehr-studios-full-logo.svg', height: 36))],
    );
  }
}

// The Agents view's sections and rows.
part of 'agents_page.dart';

/// A titled group: a dot in its color, its count, an optional hint, then its rows.
class _Section extends StatelessWidget {
  const _Section({
    required this.id,
    required this.title,
    required this.count,
    required this.children,
    this.color,
    this.hint,
  });
  final String id;
  final String title;
  final int count;
  final Color? color;
  final String? hint;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      key: ValueKey('agents-$id'),
      padding: const EdgeInsets.only(bottom: ThemeTokens.s6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              if (color != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(color: color, shape: BoxShape.circle),
                ),
                const SizedBox(width: ThemeTokens.s2),
              ],
              Text(title, style: t.heading.copyWith(fontSize: 13)),
              const SizedBox(width: ThemeTokens.s2),
              Text('$count', style: t.small.copyWith(color: t.textFaint)),
              if (hint != null) ...[
                const SizedBox(width: ThemeTokens.s3),
                Flexible(
                  child: Text(
                    hint!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.small.copyWith(color: t.textFaint),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: ThemeTokens.s3),
          DecoratedBox(
            decoration: BoxDecoration(
              color: t.surface,
              border: Border.all(color: t.border),
              borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(ThemeTokens.radius + 2),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (k, row) in children.indexed) ...[if (k > 0) const TDivider(), row],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A row that highlights on hover and opens on click.
class _Tappable extends StatefulWidget {
  const _Tappable({required this.rowKey, required this.onTap, required this.child});
  final String rowKey;
  final VoidCallback onTap;
  final Widget child;

  @override
  State<_Tappable> createState() => _TappableState();
}

class _TappableState extends State<_Tappable> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey(widget.rowKey),
        behavior: HitTestBehavior.opaque,
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: ThemeTokens.quick,
          color: _hover ? t.hover : const Color(0x00000000),
          padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s3),
          child: widget.child,
        ),
      ),
    );
  }
}

/// The issue's ID, status and title on one line.
class _IssueLine extends StatelessWidget {
  const _IssueLine(this.issue);
  final Issue issue;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Row(
      children: [
        StatusIcon(issue.status),
        const SizedBox(width: ThemeTokens.s2),
        Text(issue.id, style: t.mono.copyWith(color: t.textDim)),
        const SizedBox(width: ThemeTokens.s2),
        Expanded(
          child: Text(issue.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.body),
        ),
      ],
    );
  }
}

/// A Log line under a row: its date and text, quiet.
class _LogLine extends StatelessWidget {
  const _LogLine(this.entry, {required this.now, this.color});
  final LogEntry entry;
  final DateTime now;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final when = relativeDate(DateTime.tryParse(entry.date), now) ?? entry.date;
    return Padding(
      padding: const EdgeInsets.only(top: ThemeTokens.s2, left: 16 + ThemeTokens.s2),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$when  ',
              style: t.small.copyWith(color: t.textFaint),
            ),
            TextSpan(
              text: entry.text,
              style: t.small.copyWith(color: color ?? t.textDim),
            ),
          ],
        ),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      ),
    );
  }
}

/// An agent's mark: its initial in a circle of its own color (the same color for the same name, every time).
class AgentAvatar extends StatelessWidget {
  /// Creates the mark.
  const AgentAvatar(this.agent, {super.key, this.size = 22, this.live = false});

  /// The agent's name.
  final String agent;

  /// Its diameter.
  final double size;

  /// Whether to show a live dot.
  final bool live;

  /// [agent]'s color.
  static Color colorOf(String agent, Brightness brightness) {
    var h = 0;
    for (final c in agent.codeUnits) {
      h = (h * 31 + c) & 0x7fffffff;
    }
    final hue = (h % 360).toDouble();
    return HSLColor.fromAHSL(1, hue, .55, brightness == Brightness.dark ? .62 : .46).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final color = colorOf(agent, t.brightness);
    return SizedBox.square(
      dimension: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            decoration: BoxDecoration(
              color: color.withValues(alpha: .16),
              border: Border.all(color: color.withValues(alpha: .5)),
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              agent.isEmpty ? '?' : agent[0].toUpperCase(),
              style: t.small.copyWith(color: color, fontWeight: FontWeight.w700, fontSize: size * .46),
            ),
          ),
          if (live)
            Positioned(
              right: -1,
              bottom: -1,
              child: Container(
                width: math.max(7, size * .34),
                height: math.max(7, size * .34),
                decoration: BoxDecoration(
                  color: t.success,
                  shape: BoxShape.circle,
                  border: Border.all(color: t.surface, width: 1.5),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A claim: who, on what, for how long, how far through its criteria, and the latest Log line. A stalled one offers
/// Release.
class _ClaimRow extends StatelessWidget {
  const _ClaimRow(this.claim, {required this.now, required this.onOpen, this.onRelease});
  final AgentClaim claim;
  final DateTime now;
  final VoidCallback onOpen;
  final VoidCallback? onRelease;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final c = claim;
    final since = c.since == null ? null : elapsed(c.since!, now);
    return _Tappable(
      rowKey: 'agents-claim-${c.issue.id}',
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AgentAvatar(c.agent, live: c.live),
          const SizedBox(width: ThemeTokens.s3),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Text(c.agent, style: t.body.copyWith(fontWeight: FontWeight.w600)),
                    if (c.session != null) ...[
                      const SizedBox(width: ThemeTokens.s2),
                      Flexible(
                        child: Text(
                          c.session!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.mono.copyWith(color: t.textFaint, fontSize: 11),
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (c.criteria > 0) ...[
                      TProgress(c.checked / c.criteria, width: 56),
                      const SizedBox(width: ThemeTokens.s2),
                      SizedBox(
                        width: 34,
                        child: Text(
                          '${c.checked}/${c.criteria}',
                          maxLines: 1,
                          softWrap: false,
                          style: t.small.copyWith(fontFeatures: const [FontFeature.tabularFigures()]),
                        ),
                      ),
                    ],
                    SizedBox(
                      width: 112,
                      child: Text(
                        since == null ? '' : (c.live ? 'for $since' : 'claimed $since ago'),
                        key: ValueKey('agents-since-${c.issue.id}'),
                        textAlign: TextAlign.right,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.fade,
                        style: t.small.copyWith(
                          color: c.live ? t.textDim : t.textFaint,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (onRelease != null) ...[
                      const SizedBox(width: ThemeTokens.s3),
                      TButton('Release', key: ValueKey('agents-release-${c.issue.id}'), onPressed: onRelease),
                    ],
                  ],
                ),
                const SizedBox(height: ThemeTokens.s2),
                _IssueLine(c.issue),
                if (c.lastLog != null) _LogLine(c.lastLog!, now: now),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// An issue waiting on a person, with what was asked.
class _WaitingRow extends StatelessWidget {
  const _WaitingRow(this.waiting, {required this.now, required this.onOpen});
  final WaitingIssue waiting;
  final DateTime now;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return _Tappable(
      rowKey: 'agents-waiting-${waiting.issue.id}',
      onTap: onOpen,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _IssueLine(waiting.issue),
          if (waiting.lastLog != null) _LogLine(waiting.lastLog!, now: now, color: t.text),
        ],
      ),
    );
  }
}

/// A day's heading in the feed.
class _DayHeading extends StatelessWidget {
  const _DayHeading(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      color: t.raised,
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s4, vertical: ThemeTokens.s2),
      child: Text(
        label,
        style: t.small.copyWith(color: t.textFaint, fontWeight: FontWeight.w500),
      ),
    );
  }
}

/// A Log line in the feed: who, on which issue, what they wrote.
class _ActivityRow extends StatelessWidget {
  const _ActivityRow(this.line, {required this.onOpen});
  final AgentLogLine line;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final e = line.entry;
    return _Tappable(
      rowKey: 'agents-activity-${line.issue.id}-${e.line}',
      onTap: onOpen,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          AgentAvatar(line.agent, size: 18),
          const SizedBox(width: ThemeTokens.s3),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: line.agent,
                    style: t.body.copyWith(fontWeight: FontWeight.w600),
                  ),
                  if (e.session != null)
                    TextSpan(
                      text: '  ${e.session}',
                      style: t.mono.copyWith(color: t.textFaint, fontSize: 11),
                    ),
                  TextSpan(
                    text: '  on  ',
                    style: t.small.copyWith(color: t.textFaint),
                  ),
                  TextSpan(
                    text: line.issue.id,
                    style: t.mono.copyWith(color: t.textDim),
                  ),
                  TextSpan(
                    text: '  ${line.issue.title}',
                    style: t.small.copyWith(color: t.textDim),
                  ),
                  TextSpan(text: '\n${e.text}', style: t.body.copyWith(height: 1.6)),
                ],
              ),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// A quiet line where a section has nothing.
class _Quiet extends StatelessWidget {
  const _Quiet(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Padding(
      padding: const EdgeInsets.all(ThemeTokens.s4),
      child: Text(text, style: t.small.copyWith(color: t.textFaint)),
    );
  }
}

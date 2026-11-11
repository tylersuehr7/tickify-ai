import 'dart:async';

import 'package:flutter/widgets.dart';

import '../application/ui/theme.dart';
import '../application/ui/widgets.dart';
import '../state/actions.dart';
import '../state/controller.dart';
import '../state/prompts.dart';
import 'authoring_dialogs.dart';
import 'shell_scope.dart';

/// "Build with AI" / "Write with AI": a pill with a sparkle that builds a prompt (on tap, from the files as they are now)
/// and shows it. A [PromptKind.draft] button is the quieter outline of the two.
class AiPromptButton extends StatefulWidget {
  /// Creates the button; [title] names what the prompt is for, [build] makes it.
  const AiPromptButton({super.key, required this.title, required this.build, this.kind = PromptKind.work});

  /// Work the item, or write its content.
  final PromptKind kind;

  /// "ORB-007 Frontmatter writer".
  final String title;

  /// Makes the prompt.
  final String Function() build;

  @override
  State<AiPromptButton> createState() => _AiPromptButtonState();
}

class _AiPromptButtonState extends State<AiPromptButton> {
  var _hover = false;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final draft = widget.kind == PromptKind.draft;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        key: ValueKey(draft ? 'write-with-ai' : 'ai-prompt'),
        behavior: HitTestBehavior.opaque,
        onTap: () => ShellCommands.of(context)?.showPrompt(widget.title, widget.build(), kind: widget.kind),
        child: AnimatedContainer(
          duration: TickityThemeTokens.quick,
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: TickityThemeTokens.s3 + 2),
          decoration: BoxDecoration(
            color: t.accent.withValues(alpha: _hover ? (draft ? .1 : .2) : (draft ? 0 : .12)),
            border: Border.all(color: t.accent.withValues(alpha: .35)),
            borderRadius: BorderRadius.circular(99),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (draft)
                SizedBox.square(dimension: 13, child: CustomPaint(painter: PenPainter(t.accent)))
              else
                SizedBox.square(dimension: 13, child: CustomPaint(painter: SparklePainter(t.accent))),
              const SizedBox(width: TickityThemeTokens.s2 + 1),
              Text(
                draft ? 'Write with AI' : 'Build with AI',
                style: t.small.copyWith(fontSize: 12, color: t.accent, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A pen nib writing, with a spark: "Write with AI".
class PenPainter extends CustomPainter {
  /// Creates the painter.
  PenPainter(this.color);

  /// Stroke and fill color.
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    // A pencil at 45°, tip at the bottom left.
    canvas.drawPath(
      Path()
        ..moveTo(w * .14, w * .86)
        ..lineTo(w * .2, w * .62)
        ..lineTo(w * .64, w * .18)
        ..lineTo(w * .82, w * .36)
        ..lineTo(w * .38, w * .8)
        ..close(),
      stroke,
    );
    canvas.drawLine(Offset(w * .54, w * .28), Offset(w * .72, w * .46), stroke);
    // The spark.
    final r = w * .14, at = Offset(w * .86, w * .12);
    canvas.drawPath(
      Path()
        ..moveTo(at.dx, at.dy - r)
        ..quadraticBezierTo(at.dx, at.dy, at.dx + r, at.dy)
        ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + r)
        ..quadraticBezierTo(at.dx, at.dy, at.dx - r, at.dy)
        ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - r)
        ..close(),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(PenPainter old) => old.color != color;
}

/// A sparkle: a four-point star with a small one beside it.
class SparklePainter extends CustomPainter {
  /// Creates the painter.
  SparklePainter(this.color);

  /// Fill color.
  final Color color;

  void _star(Canvas canvas, Offset at, double r) => canvas.drawPath(
    Path()
      ..moveTo(at.dx, at.dy - r)
      ..quadraticBezierTo(at.dx, at.dy, at.dx + r, at.dy)
      ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy + r)
      ..quadraticBezierTo(at.dx, at.dy, at.dx - r, at.dy)
      ..quadraticBezierTo(at.dx, at.dy, at.dx, at.dy - r)
      ..close(),
    Paint()..color = color,
  );

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    _star(canvas, Offset(w * .42, w * .58), w * .42);
    _star(canvas, Offset(w * .82, w * .2), w * .18);
  }

  @override
  bool shouldRepaint(SparklePainter old) => old.color != color;
}

/// The prompt, to read before copying: the text as an agent will get it, its size, and Copy (↵).
class PromptDialog extends StatelessWidget {
  /// Creates the dialog.
  const PromptDialog({
    super.key,
    required this.controller,
    required this.title,
    required this.text,
    required this.onClose,
    this.kind = PromptKind.work,
  });

  /// Work the item, or write its content.
  final PromptKind kind;

  /// App state (for the "Copied" notice).
  final WorkspaceController controller;

  /// What it is for.
  final String title;

  /// The prompt.
  final String text;

  /// Closes it.
  final VoidCallback onClose;

  void _copy() {
    unawaited(copyText(text));
    controller.notice.value = Notice('Copied the prompt for $title. Paste it into your agent.');
    onClose();
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final words = RegExp(r'\S+').allMatches(text).length;
    return DialogFrame(
      title: '${kind == PromptKind.draft ? 'Write with AI' : 'Build with AI'} · $title',
      width: 720,
      onClose: onClose,
      onSubmit: _copy,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            kind == PromptKind.draft
                ? 'Asks an agent to draft this file\'s content from what it references (with paths it can open), '
                      'without starting the work. Paste it into your agent, then review the draft here.'
                : 'Everything an agent needs to work it: what it is, what it references (with paths it can open), and '
                      'the tickify workflow to follow.',
            style: t.dim,
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          Container(
            key: const ValueKey('prompt-text'),
            constraints: const BoxConstraints(maxHeight: 440),
            decoration: BoxDecoration(
              color: t.bg,
              border: Border.all(color: t.border),
              borderRadius: BorderRadius.circular(TickityThemeTokens.radius),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(TickityThemeTokens.s4),
              child: Text(text, style: t.mono.copyWith(fontSize: 12, height: 1.5, color: t.text)),
            ),
          ),
          const SizedBox(height: TickityThemeTokens.s4),
          Row(
            children: [
              Text('$words words', style: t.small.copyWith(color: t.textFaint)),
              const Spacer(),
              TButton('Close', kind: ButtonKind.ghost, shortcut: 'esc', onPressed: onClose),
              const SizedBox(width: TickityThemeTokens.s2),
              TButton(
                'Copy prompt',
                key: const ValueKey('copy-prompt'),
                kind: ButtonKind.primary,
                shortcut: '⌘↵',
                onPressed: _copy,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

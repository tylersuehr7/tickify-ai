// What the shell says over the page: the toast after an edit, and the banner of a folder it will not write to.
import 'dart:async';

import 'package:flutter/widgets.dart';

import '../common/theme.dart';
import '../common/widgets.dart';
import '../data/workspace_repository.dart';

/// The last [Notice], shown for a few seconds at the bottom of the window.
class NoticeToast extends StatefulWidget {
  /// Creates the toast.
  const NoticeToast({super.key, required this.notice});

  /// The notice to show.
  final ValueNotifier<Notice?> notice;

  @override
  State<NoticeToast> createState() => _NoticeToastState();
}

class _NoticeToastState extends State<NoticeToast> {
  Notice? _shown;
  Timer? _hide;

  @override
  void initState() {
    super.initState();
    widget.notice.addListener(_changed);
  }

  @override
  void dispose() {
    widget.notice.removeListener(_changed);
    _hide?.cancel();
    super.dispose();
  }

  void _changed() {
    _hide?.cancel();
    setState(() => _shown = widget.notice.value);
    _hide = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _shown = null);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    final n = _shown;
    if (n == null) return const SizedBox.shrink();
    return Center(
      child: Container(
        key: const ValueKey('notice'),
        constraints: const BoxConstraints(maxWidth: 560),
        padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6 - 4, vertical: ThemeTokens.s3 + 1),
        decoration: BoxDecoration(
          color: t.surface,
          border: Border.all(color: n.error ? t.danger.withValues(alpha: .6) : t.border),
          borderRadius: BorderRadius.circular(99),
          boxShadow: ThemeTokens.popoverShadow,
        ),
        child: TText(n.text, color: n.error ? t.danger : null, maxLines: 2),
      ),
    );
  }
}

/// The read-only banner (PRD WS-6, WS-7): this folder isn't a workspace in this format, so TickifyAI won't write to
/// it.
class ReadOnlyBanner extends StatelessWidget {
  /// Creates the banner.
  const ReadOnlyBanner({super.key, required this.reason, this.onInit, this.onConvert});

  /// Why (from `WorkspaceInfo.notWritableReason`).
  final String reason;

  /// Offers to make the folder a workspace, when it can be one.
  final VoidCallback? onInit;

  /// Converts a copy of an older-format workspace and opens it, when it is one.
  final VoidCallback? onConvert;

  @override
  Widget build(BuildContext context) {
    final t = TickifyTheme.of(context);
    return Container(
      key: const ValueKey('read-only'),
      padding: const EdgeInsets.symmetric(horizontal: ThemeTokens.s6, vertical: ThemeTokens.s3),
      decoration: BoxDecoration(
        color: t.warning.withValues(alpha: .14),
        border: Border(bottom: BorderSide(color: t.warning.withValues(alpha: .5))),
      ),
      child: Row(
        children: [
          TText('Read-only', color: t.warning),
          const SizedBox(width: ThemeTokens.s4),
          Expanded(child: TText('$reason. TickifyAI will not write to this folder.', maxLines: null)),
          if (onInit != null) ...[
            const SizedBox(width: ThemeTokens.s4),
            TButton(
              'Make TickifyAI workspace…',
              key: const ValueKey('banner-init'),
              kind: ButtonKind.primary,
              onPressed: onInit,
            ),
          ],
          if (onConvert != null) ...[
            const SizedBox(width: ThemeTokens.s4),
            TButton(
              'Convert a copy',
              key: const ValueKey('banner-convert'),
              kind: ButtonKind.primary,
              onPressed: onConvert,
            ),
          ],
        ],
      ),
    );
  }
}

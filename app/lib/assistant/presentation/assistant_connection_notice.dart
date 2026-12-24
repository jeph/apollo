import 'dart:async';

import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:flutter/widgets.dart';

/// Tells about the connection without taking any space. It says nothing about a
/// short wait, because Apollo often connects again when the sheet opens.
class AssistantConnectionNotice extends StatefulWidget {
  const new({
    required this.snapshot,
    required this.onRetry,
    this.title,
    super.key,
  });

  final ChatConnectionSnapshot snapshot;
  final VoidCallback onRetry;

  /// What the notice takes the place of. Without this it floats.
  final Widget? title;

  @override
  State<AssistantConnectionNotice> createState() =>
      _AssistantConnectionNoticeState();
}

class _AssistantConnectionNoticeState extends State<AssistantConnectionNotice> {
  static const _shortWait = Duration(seconds: 1);

  /// As high as the buttons beside the title.
  static const _height = 40.0;

  Timer? _timer;
  bool _waitsLong = false;
  bool _waitsTooLong = false;

  @override
  void initState() {
    super.initState();
    _follow();
  }

  @override
  void didUpdateWidget(AssistantConnectionNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    _follow();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _follow() {
    if (!widget.snapshot.isInterrupted) {
      _timer?.cancel();
      _timer = null;
      _waitsLong = _waitsTooLong = false;
      return;
    }
    _timer ??= Timer(_shortWait, () {
      setState(() => _waitsLong = true);
      _timer = Timer(
        ChatConnectionLabel.warningDelay - _shortWait,
        () => setState(() => _waitsTooLong = true),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final title = widget.title;
    final snapshot = widget.snapshot;
    final failed = snapshot.hasFailed || _waitsTooLong;
    final shown = failed || _waitsLong;
    final notice = AnimatedSwitcher(
      duration: duration,
      child: shown
          ? ChatConnectionLabel(
              key: ValueKey(failed),
              snapshot: snapshot,
              connecting: !failed,
              floating: title == null,
              onRetry: widget.onRetry,
            )
          : const SizedBox.shrink(),
    );
    if (title == null) return notice;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        AnimatedOpacity(
          opacity: shown ? 0 : 1,
          duration: duration,
          alwaysIncludeSemantics: true,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: _height),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: title,
            ),
          ),
        ),
        Positioned.fill(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: notice,
          ),
        ),
      ],
    );
  }
}

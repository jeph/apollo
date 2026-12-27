import 'dart:async';

import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:flutter/widgets.dart';

/// Tells about the connection without taking any space. It says nothing about a
/// short wait, because Apollo often connects again when the sheet opens.
class const AssistantConnectionNotice({
  required final ChatConnectionSnapshot snapshot,
  required final VoidCallback onRetry,

  /// What the notice takes the place of.
  required final Widget title,
  super.key,
}) extends StatefulWidget {
  @override
  State<AssistantConnectionNotice> createState() =>
      _AssistantConnectionNoticeState();
}

class _AssistantConnectionNoticeState()
    extends State<AssistantConnectionNotice> {
  static const _shortWait = Duration(seconds: 1);

  /// Long enough to see that a tap did something, however fast it fails.
  static const _shortestRetry = Duration(milliseconds: 800);

  /// As high as the buttons beside the title.
  static const _height = 40.0;

  Timer? _timer;
  bool _waitsLong = false;
  bool _waitsTooLong = false;
  Timer? _retryTimer;
  bool _isRetrying = false;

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
    _retryTimer?.cancel();
    super.dispose();
  }

  void _follow() {
    if (!widget.snapshot.isInterrupted) {
      _timer?.cancel();
      _timer = null;
      _retryTimer?.cancel();
      _retryTimer = null;
      _waitsLong = _waitsTooLong = _isRetrying = false;
      return;
    }
    _followRetry();
    _timer ??= Timer(_shortWait, () {
      setState(() => _waitsLong = true);
      _timer = Timer(
        ChatConnectionLabel.warningDelay - _shortWait,
        () => setState(() => _waitsTooLong = true),
      );
    });
  }

  void _retry() {
    widget.onRetry();
    _retryTimer?.cancel();
    _retryTimer = Timer(_shortestRetry, () {
      _retryTimer = null;
      setState(_followRetry);
    });
    setState(() => _isRetrying = true);
  }

  void _followRetry() {
    final isConnecting =
        widget.snapshot.state == ChatGatewayConnectionState.connecting;
    if (_retryTimer == null && !isConnecting) _isRetrying = false;
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final snapshot = widget.snapshot;
    final failed = !_isRetrying && (snapshot.hasFailed || _waitsTooLong);
    final shown = failed || _isRetrying || _waitsLong;
    final notice = AnimatedSwitcher(
      duration: duration,
      child: shown
          ? ChatConnectionLabel(
              key: ValueKey(failed),
              snapshot: snapshot,
              connecting: !failed,
              floating: false,
              onRetry: _retry,
            )
          : const SizedBox.shrink(),
    );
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
              child: widget.title,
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

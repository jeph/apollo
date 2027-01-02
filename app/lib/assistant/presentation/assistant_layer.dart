import 'dart:async';

import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/presentation/assistant_bubble_reporter.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/assistant/presentation/assistant_surface.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:flutter/widgets.dart';

class const AssistantLayer({
  required final AssistantController controller,
  required final ChatController primary,
  required final AssistantBubbleRepository bubble,

  /// Shows the list of chats in the app, once the sheet is gone.
  required final VoidCallback onOpenList,

  /// Builds the app underneath. It receives the sheet's chat while the sheet
  /// covers it, and stays alive but hidden during that time.
  required final Widget Function(ChatController? assistantChat) builder,
  super.key,
}) extends StatefulWidget {
  @override
  State<AssistantLayer> createState() => _AssistantLayerState();
}

class _AssistantLayerState() extends State<AssistantLayer> {
  late final AppLifecycleListener _lifecycle;
  late final AssistantBubbleReporter _reporter;
  late final _surface = AssistantSurface(
    assistant: widget.controller,
    primary: widget.primary,
    onOpenList: () => widget.onOpenList(),
  );
  ChatController? _chat;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(widget.controller.checkScreenAccess()),
    );
    widget.controller.addListener(_changed);
    _reporter = AssistantBubbleReporter(
      bubble: widget.bubble,
      assistant: widget.controller,
      primary: widget.primary,
    );
    _sync();
  }

  @override
  void didUpdateWidget(AssistantLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reporter.dispose();
    widget.controller.removeListener(_changed);
    _surface.dispose();
    super.dispose();
  }

  void _changed() {
    final previous = _chat;
    _sync();
    if (_chat == previous) return;
    _uncover();
    setState(() {});
    // The app may be paused already, but the closed sheet still has to go.
    if (_chat == null) WidgetsBinding.instance.scheduleForcedFrame();
    _surface.chatChanged();
  }

  void _sync() {
    _surface.report();
    _chat = _surface.chat;
  }

  /// Takes away the pages above this one. A pop would show them once more on
  /// their way out.
  void _uncover() {
    final navigator = Navigator.of(context);
    late Route<dynamic> top;
    bool isTop(Route<dynamic> route) {
      top = route;
      return true;
    }

    navigator.popUntil(isTop);
    while (!top.isFirst) {
      navigator
        ..removeRoute(top)
        ..popUntil(isTop);
    }
  }

  @override
  Widget build(BuildContext context) {
    final chat = _chat;
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: chat == null,
          maintainState: true,
          child: widget.builder(chat),
        ),
        if (chat != null) ...[
          NoticeHost(
            key: ObjectKey(chat),
            controller: chat,
            showBanners: false,
            child: const SizedBox.shrink(),
          ),
          AssistantSheet(
            key: ValueKey(widget.controller.openings),
            controller: widget.controller,
            onOpenApp: _surface.openApp,
          ),
        ],
      ],
    );
  }
}

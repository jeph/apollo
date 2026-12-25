import 'dart:async';

import 'package:apollo/assistant/domain/assistant_bubble.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_bubble_reporter.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:flutter/widgets.dart';

class AssistantLayer extends StatefulWidget {
  const new({
    required this.controller,
    required this.primary,
    required this.bubble,
    required this.onOpenList,
    required this.builder,
    super.key,
  });

  final AssistantController controller;
  final ChatController primary;
  final AssistantBubbleRepository bubble;

  /// Shows the list of chats in the app, once the sheet is gone.
  final VoidCallback onOpenList;

  /// Builds the app underneath. It receives the sheet's chat while the sheet
  /// covers it, and stays alive but hidden during that time.
  final Widget Function(ChatController? assistantChat) builder;

  @override
  State<AssistantLayer> createState() => _AssistantLayerState();
}

class _AssistantLayerState extends State<AssistantLayer> {
  late final AppLifecycleListener _lifecycle;
  late AssistantBubbleReporter _reporter;
  ChatController? _chat;
  bool _opensList = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(widget.controller.checkScreenAccess()),
    );
    widget.controller.addListener(_changed);
    _reporter = _createReporter();
    _sync();
  }

  AssistantBubbleReporter _createReporter() => AssistantBubbleReporter(
    bubble: widget.bubble,
    assistant: widget.controller,
    primary: widget.primary,
  );

  @override
  void didUpdateWidget(AssistantLayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
    if (oldWidget.primary != widget.primary) {
      oldWidget.primary.visibility.assistant(null, open: false);
    }
    if (oldWidget.controller != widget.controller ||
        oldWidget.primary != widget.primary ||
        oldWidget.bubble != widget.bubble) {
      _reporter.dispose();
      _reporter = _createReporter();
    }
    _sync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _reporter.dispose();
    widget.controller.removeListener(_changed);
    widget.primary.visibility.assistant(null, open: false);
    super.dispose();
  }

  void _changed() {
    final previous = _chat;
    _sync();
    if (_chat == previous) return;
    _uncover();
    setState(() {});
    // Android has already paused the app, but the closed sheet still has to go.
    if (_chat == null) WidgetsBinding.instance.scheduleForcedFrame();
    final opensList = _opensList && _chat == null;
    _opensList = false;
    if (opensList) widget.onOpenList();
  }

  void _sync() {
    final controller = widget.controller;
    final chat = controller.isOpen ? controller.chat : null;
    widget.primary.visibility.assistant(
      controller.place == AssistantPlace.chat
          ? chat?.activeConversationId
          : null,
      open: chat != null,
      screen: controller.screenConversationId,
      canControlPhone: controller.canControlPhone,
      isScreenInUse: controller.isScreenInUse,
      live: controller.liveConversationId,
      telling: controller.tellingConversationId,
    );
    if (chat == _chat) return;
    _chat = chat;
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

  Future<void> _openApp() async {
    final settled = widget.controller.settle();
    final from = widget.controller.chat;
    final to = widget.primary;
    // A new chat only gets its place once its first message is on its way.
    if (from.activeConversationId == null) await settled;
    if (!mounted || widget.controller.chat != from) return;
    switch (widget.controller.place) {
      case AssistantPlace.inbox:
        to.openInbox();
      case AssistantPlace.allChats:
        _opensList = true;
      case AssistantPlace.chat:
        _takeAlong(from, to);
    }
    await widget.controller.openApp();
  }

  void _takeAlong(ChatController from, ChatController to) {
    if (from.activeConversationId case final id?) {
      to.openConversation(id);
    } else if (from.activeInboxCard case final card?) {
      to.openInboxCard(card);
    } else {
      to.startNewConversation();
    }
    if (to.page.draft.isEmpty && to.page.draftAttachments.isEmpty) {
      to.page
        ..draft = from.page.draft
        ..draftAttachments = from.page.draftAttachments;
      from.page
        ..draft = ''
        ..draftAttachments = const [];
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
            onOpenApp: _openApp,
          ),
        ],
      ],
    );
  }
}

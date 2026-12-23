import 'dart:async';

import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:flutter/widgets.dart';

class AssistantLayer extends StatefulWidget {
  const new({
    required this.controller,
    required this.primary,
    required this.builder,
    super.key,
  });

  final AssistantController controller;
  final ChatController primary;

  /// Builds the app underneath. It receives the sheet's chat while the sheet
  /// covers it, and stays alive but hidden during that time.
  final Widget Function(ChatController? assistantChat) builder;

  @override
  State<AssistantLayer> createState() => _AssistantLayerState();
}

class _AssistantLayerState extends State<AssistantLayer> {
  late final AppLifecycleListener _lifecycle;
  ChatController? _chat;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () => unawaited(widget.controller.checkScreenAccess()),
    );
    widget.controller.addListener(_changed);
    _sync();
  }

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
    _sync();
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    widget.controller.removeListener(_changed);
    widget.primary.visibility.assistant(null, open: false);
    super.dispose();
  }

  void _changed() {
    final previous = _chat;
    _sync();
    if (_chat == previous) return;
    setState(() {});
    // Android has already paused the app, but the closed sheet still has to go.
    if (_chat == null) WidgetsBinding.instance.scheduleForcedFrame();
  }

  void _sync() {
    final controller = widget.controller;
    final chat = controller.isOpen ? controller.chat : null;
    widget.primary.visibility.assistant(
      chat?.activeConversationId,
      open: chat != null,
      canShowScreen: controller.canShowScreen,
    );
    if (chat == _chat) return;
    _chat = chat;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).popUntil((route) => route.isFirst);
    });
  }

  void _openApp() {
    final from = widget.controller.chat;
    final to = widget.primary;
    if (from.activeConversationId case final id?) {
      to.openConversation(id);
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
    unawaited(widget.controller.openApp());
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
          AssistantSheet(controller: widget.controller, onOpenApp: _openApp),
        ],
      ],
    );
  }
}

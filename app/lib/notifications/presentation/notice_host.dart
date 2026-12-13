import 'dart:async';

import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/notifications/domain/notice.dart';
import 'package:apollo/notifications/presentation/in_app_banner.dart';
import 'package:material_ui/material_ui.dart';

class NoticeHost extends StatefulWidget {
  const new({
    required this.controller,
    required this.child,
    this.showingChat = true,
    this.showBanners = true,
    super.key,
  });

  final bool showingChat;
  final bool showBanners;
  final ChatController controller;
  final Widget child;

  @override
  State<NoticeHost> createState() => _NoticeHostState();
}

class _NoticeHostState extends State<NoticeHost> with WidgetsBindingObserver {
  late final StreamSubscription<Notice> _subscription;
  late final StreamSubscription<String> _deletions;
  OverlayEntry? _entry;
  Notice? _notice;
  Timer? _timer;
  bool _scheduled = false;
  bool _current = false;
  bool _promptShown = false;

  ChatController get _controller => widget.controller;
  bool get _foreground =>
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller.addListener(_scheduleRead);
    _subscription = _controller.notices.listen(_receive);
    _deletions = _controller.deletedConversations.listen((id) {
      if (_notice?.conversationId == id) _dismiss();
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _current = ModalRoute.isCurrentOf(context) ?? true;
    _scheduleRead();
  }

  @override
  void didUpdateWidget(NoticeHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.showingChat && !oldWidget.showingChat) _scheduleRead();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _dismiss();
      return;
    }
    _scheduleRead();
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _visible(Notice notice) =>
      widget.showingChat &&
      _current &&
      (notice.kind == NoticeKind.inbox
          ? _controller.showingInbox
          : _controller.activeConversationId == notice.conversationId &&
                (notice.kind != NoticeKind.reply || _controller.atBottom));

  void _scheduleRead() {
    if (_scheduled || !_foreground) return;
    _scheduled = true;
    WidgetsBinding.instance.ensureVisualUpdate();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (!mounted || !_foreground) return;
      if (_current && widget.showingChat) {
        _controller.markVisibleConversationRead();
      }
      final notice = _notice;
      if (notice == null) return;
      if (_visible(notice) || _alreadyRead(notice)) {
        _dismiss();
        return;
      }
      if (notice.promptId != null) {
        final active = _controller.activePromptFor(notice.conversationId);
        if (active?.promptId == notice.promptId) {
          _promptShown = true;
        } else if (_promptShown) {
          _dismiss();
        }
      }
    });
  }

  bool _alreadyRead(Notice notice) {
    final id = notice.messageId;
    if (id == null) return false;
    final thread = _controller.conversations
        .where((c) => c.id == notice.conversationId)
        .firstOrNull;
    return (thread?.lastReadMessageId ?? 0) >= id;
  }

  void _receive(Notice notice) {
    _controller.receiveNotice(
      notice,
      acknowledge:
          _foreground && (notice.kind != NoticeKind.reply || _visible(notice)),
    );
    if (!widget.showBanners || !_foreground || _visible(notice)) return;
    _dismiss();
    _notice = notice;
    _entry = OverlayEntry(builder: (_) => _buildBanner(notice));
    Overlay.of(context).insert(_entry!);
    _timer = Timer(const Duration(seconds: 6), _dismiss);
  }

  void _dismiss() {
    _timer?.cancel();
    _timer = null;
    _entry
      ?..remove()
      ..dispose();
    _entry = null;
    _notice = null;
    _promptShown = false;
  }

  void _open(Notice notice) {
    _dismiss();
    Navigator.of(context).popUntil((route) => route.isFirst);
    if (notice.kind == NoticeKind.inbox) {
      _controller.openInbox();
    } else {
      _controller.openConversation(notice.conversationId);
    }
  }

  Widget _bannerContent(Notice notice) => ListenableBuilder(
    listenable: _controller,
    builder: (context, _) {
      final thread = _controller.conversations
          .where((c) => c.id == notice.conversationId)
          .firstOrNull;
      return InAppBanner(
        title: notice.kind == NoticeKind.inbox
            ? 'Inbox'
            : resolveConversationDisplayTitle(thread),
        body: notice.body,
        kind: notice.kind,
        onTap: () => _open(notice),
      );
    },
  );
  Widget _buildBanner(Notice notice) => Positioned(
    top: 0,
    left: 0,
    right: 0,
    child: SafeArea(
      bottom: false,
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 12),
            child: Dismissible(
              key: ValueKey(notice.eventId),
              direction: DismissDirection.up,
              resizeDuration: null,
              onDismissed: (_) => _dismiss(),
              child: _bannerContent(notice),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_scheduleRead);
    unawaited(_subscription.cancel());
    unawaited(_deletions.cancel());
    _dismiss();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

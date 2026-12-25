import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/overlay/domain/bubble_platform.dart' show BubbleStatus;
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/overlay/presentation/bubble_panel.dart';
import 'package:material_ui/material_ui.dart';

class BubbleLayer extends StatefulWidget {
  const new({
    required this.controller,
    required this.primary,
    required this.child,
    required this.sharedContent,
    this.assistantChat,
    super.key,
  });
  final BubbleController controller;
  final ChatController primary;
  final Widget child;
  final Stream<SharedContent> sharedContent;

  /// The chat in the assistant sheet while the sheet covers this layer.
  final ChatController? assistantChat;

  @override
  State<BubbleLayer> createState() => _BubbleLayerState();
}

final class _BubbleLayerState extends State<BubbleLayer>
    with WidgetsBindingObserver {
  final _threads = <String>{};
  final GlobalKey<State<StatefulWidget>> _panel = GlobalKey();
  late final StreamSubscription<String?> _selections;
  late final StreamSubscription<String> _closures;
  late final StreamSubscription<String> _deletions;
  late final StreamSubscription<void> _syncChanges;
  ChatController? _overlay;
  String? _opening;
  bool _visible = false;
  bool _animateSelection = false;
  bool get _switcher => _overlay == null;
  bool _scheduled = false;
  bool _covered = false;
  BubbleController get _host => widget.controller;
  late final StreamSubscription<SharedContent> _shares;
  ChatController get _chat =>
      _visible ? _overlay ?? widget.primary : widget.primary;
  String? get _selected => switch (_overlay) {
    null || ChatController(showingInbox: true) => '',
    ChatController(:final activeConversationId) => activeConversationId,
  };
  String? get _collapseTarget => switch (_overlay) {
    null => '',
    ChatController(showingInbox: true) => null,
    ChatController(:final activeConversationId) => activeConversationId,
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _host.addListener(_visibilityChanged);
    _selections = _host.selections.listen(_tapBubble);
    _shares = widget.sharedContent.listen((content) {
      _opening = null;
      _openPanel().routeSharedContent(content);
    });
    _closures = _host.closures.listen(_close);
    _deletions = widget.primary.deletedConversations.listen(_close);
    _syncChanges = widget.primary.conversationSyncChanges.listen(
      (_) => _scheduleRender(),
    );
    widget.primary.addListener(_scheduleRender);
    _syncVisibility();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _host.removeListener(_visibilityChanged);
    widget.primary.visibility.overlay(null, expanded: false);
    widget.primary.removeListener(_scheduleRender);
    unawaited(_selections.cancel());
    unawaited(_shares.cancel());
    unawaited(_closures.cancel());
    unawaited(_deletions.cancel());
    unawaited(_syncChanges.cancel());
    _overlay?.dispose();
    super.dispose();
  }

  void _visibilityChanged() => setState(_syncVisibility);

  void _syncVisibility() {
    if (!_host.enabled) {
      _threads.clear();
      _showConversations();
    }
    final visible = _host.enabled && _host.expanded;
    if (_visible == visible) return;
    _visible = visible;
    _animateSelection = false;
    _opening = null;
    if (!visible) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _visible) {
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
  }

  void _showConversations() {
    _overlay?.dispose();
    _overlay = null;
  }

  ChatController _openPanel() {
    _animateSelection = true;
    return _overlay ??= widget.primary.createView()..addListener(_changed);
  }

  void _changed() {
    final id = _overlay?.activeConversationId;
    if (id != null && _threads.add(id)) _scheduleRender();
    if (_visible) setState(() {});
  }

  void _tapBubble(String? id) {
    if (!_visible) return;
    if (id != null && id == _collapseTarget) {
      unawaited(_host.dismiss());
      return;
    }
    _select(id);
  }

  void _select(String? id, {int? messageId}) {
    if (!_visible) return;
    FocusManager.instance.primaryFocus?.unfocus();
    _opening = null;
    if (id == '') {
      setState(_showConversations);
      return;
    }
    if (id == null) {
      _openPanel().startNewConversation();
      setState(() {});
      return;
    }
    _opening = id;
    unawaited(_openLoaded(id, messageId));
  }

  Future<void> _openLoaded(String id, int? messageId) async {
    final conversation = await widget.primary.loadConversation(id);
    if (!mounted || _opening != id) return;
    _opening = null;
    final panel = _openPanel()..openLoadedConversation(conversation);
    if (messageId != null) panel.openConversation(id, messageId: messageId);
  }

  void _openInbox() {
    _opening = null;
    _openPanel().openInbox();
  }

  void _close(String id) {
    if (_opening == id) _opening = null;
    if (!_threads.remove(id)) return;
    if (_overlay?.activeConversationId == id) {
      if (_visible) FocusManager.instance.primaryFocus?.unfocus();
      setState(_showConversations);
    }
    _scheduleRender();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!WidgetsBinding.instance.framesEnabled) _scheduled = false;
    _scheduleRender();
  }

  void _scheduleRender() {
    if (!_host.enabled || _scheduled) return;
    _scheduled = true;
    if (!_visible || !WidgetsBinding.instance.framesEnabled) {
      scheduleMicrotask(_render);
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _render());
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  bool _isUnread(String id, String? reading) =>
      id != reading && _chat.isConversationUnread(id);

  BubbleStatus _status(String id, String? reading) {
    if (_chat.isConversationWorking(id) && _chat.activePromptFor(id) == null) {
      return BubbleStatus.working;
    }
    return _isUnread(id, reading) ? BubbleStatus.unread : BubbleStatus.idle;
  }

  void _render() {
    _scheduled = false;
    if (!mounted || !_host.enabled) return;
    final foreground =
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    final box = _visible && !_covered && foreground
        ? _panel.currentContext?.findRenderObject() as RenderBox?
        : null;
    final origin = box?.localToGlobal(Offset.zero);
    final ratio = MediaQuery.devicePixelRatioOf(context);
    final showingChat = foreground && !_covered && (!_visible || !_switcher);
    final readable = widget.assistantChat ?? (showingChat ? _chat : null);
    final reading = foreground && (readable?.atBottom ?? false)
        ? readable!.activeConversationId
        : null;
    final unread = (
      inbox: _chat.inboxCards.where((c) => !c.isRead).length,
      chats: [
        for (final c in _chat.conversations)
          if (_isUnread(c.id, reading)) c.id,
      ],
      reading: reading,
      synced: foreground && widget.primary.conversationsSynced,
    );
    final conversations = {
      for (final c in widget.primary.conversations)
        if (_threads.contains(c.id)) c.id: c,
    };
    unawaited(
      _host.render(
        threads: {
          for (final id in _threads)
            id: (
              title: resolveConversationDisplayTitle(conversations[id]),
              emoji: conversationEmojiFor(conversations[id]?.emoji),
              color: conversationColorFor(id).toARGB32(),
              status: _status(id, reading),
            ),
        },
        selected: _selected,
        collapseTarget: _collapseTarget,
        unread: unread,
        dark: Theme.of(context).brightness == Brightness.dark,
        scrim: context.apolloColors.scrim.toARGB32(),
        bounds: origin == null || box == null
            ? null
            : (
                left: (origin.dx * ratio).round(),
                top: (origin.dy * ratio).round(),
                width: (box.size.width * ratio).round(),
                height: (box.size.height * ratio).round(),
              ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final assistantOpen = widget.assistantChat != null;
    _covered = assistantOpen || ModalRoute.isCurrentOf(context) == false;
    widget.primary.visibility.overlay(
      _covered ? null : _overlay?.activeConversationId,
      expanded: _visible,
    );
    _scheduleRender();
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !_visible,
          maintainState: true,
          child: widget.child,
        ),
        if (!assistantOpen)
          NoticeHost(
            key: ValueKey((_chat, _visible)),
            controller: _chat,
            showingChat: !_visible || !_switcher,
            showBanners: !_visible,
            child: const SizedBox.shrink(),
          ),
        if (_visible)
          BubblePanel(
            key: ValueKey(_switcher ? '' : _chat.activeConversationId),
            controller: _chat,
            panelKey: _panel,
            onLayout: _scheduleRender,
            switcher: _switcher,
            animateSelection: _animateSelection,
            onSelect: _select,
            onOpenInbox: _openInbox,
            onDismiss: () => unawaited(_host.dismiss()),
          ),
      ],
    );
  }
}

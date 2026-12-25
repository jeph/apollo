import 'dart:async';

import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_layer.dart';
import 'package:apollo/assistant/presentation/assistant_settings_screen.dart';
import 'package:apollo/assistant/presentation/live_question_sheet.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversation_selection.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/chat/presentation/new_conversation_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:apollo/notifications/presentation/notice_host.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/overlay/presentation/bubble_layer.dart';
import 'package:apollo/pairing/domain/paired_gateway.dart';
import 'package:apollo/settings/presentation/settings_screen.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransition;
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef _GatewaySnapshot = ({
  PairedGateway gateway,
  ChatConnectionSnapshot connection,
});

class ChatShell extends StatefulWidget {
  const new({
    required this.appearanceController,
    required this.chatController,
    required this.gateway,
    required this.onCheckConnection,
    required this.onPairDifferentGateway,
    required this.onUnpair,
    this.sharedContentReceiver,
    this.bubbles,
    this.assistant,
    this.assistantController,
    super.key,
  });

  final AppearanceController appearanceController;
  final ChatController chatController;
  final PairedGateway gateway;
  final BubbleController? bubbles;
  final AssistantSettingsPorts? assistant;
  final AssistantController? assistantController;
  final SharedContentReceiver? sharedContentReceiver;
  final VoidCallback onCheckConnection;
  final VoidCallback onPairDifferentGateway;
  final VoidCallback onUnpair;

  @override
  State<ChatShell> createState() => _ChatShellState();
}

class _ChatShellState extends State<ChatShell> with WidgetsBindingObserver {
  static const List<LogicalKeyboardKey> _recentChatKeys = [
    LogicalKeyboardKey.digit1,
    LogicalKeyboardKey.digit2,
    LogicalKeyboardKey.digit3,
    LogicalKeyboardKey.digit4,
    LogicalKeyboardKey.digit5,
    LogicalKeyboardKey.digit6,
    LogicalKeyboardKey.digit7,
    LogicalKeyboardKey.digit8,
    LogicalKeyboardKey.digit9,
  ];
  late final ValueNotifier<_GatewaySnapshot> _gatewaySnapshot;
  final _searchFocus = FocusNode();
  final _selection = ConversationSelection();
  final _composerFocus = <ChatPage, FocusNode>{};
  bool _phone = true;
  bool _sidebar = false;
  bool _defaultSplit = false;
  PageRoute<void>? _listRoute;
  LocalHistoryEntry? _sidebarEntry;
  final _entries = <ChatPage, LocalHistoryEntry>{};
  final _bubbleShares = StreamController<SharedContent>.broadcast(sync: true);
  Timer? _destinationUpdate;
  StreamSubscription<SharedContent>? _sharedContentSub;
  StreamSubscription<AssistantAppRequest>? _assistantRequests;
  bool _asksAboutLive = false;
  ChatPage? _currentPage;
  bool _onScreen = false;

  void _syncVisibility() {
    final controller = widget.chatController;
    controller.visibility.primary(
      _onScreen ? controller.activeConversationId : null,
      foreground: isChatVisible(WidgetsBinding.instance.lifecycleState),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _onScreen = TickerMode.valuesOf(context).enabled;
    _syncVisibility();
    final media = MediaQuery.of(context);
    final phone = ChatWorkspace.usesPhoneMenu(media);
    final split =
        !phone &&
        (media.size.width >= ChatWorkspace.splitBreakpoint ||
            (!isDesktop && ChatWorkspace.fold(media) != null));
    if (_phone == phone && _defaultSplit == split) return;
    _phone = phone;
    _defaultSplit = split;
    final route = _listRoute;
    final selecting = _selection.isActive;
    _sidebar = split || (!phone && (route != null || selecting));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncSidebarEntry(_sidebar && !_defaultSplit);
      if (_phone && selecting) _openConversations(context, animated: false);
    });
    if (!phone && route != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_phone && route.isActive) {
          route.navigator?.removeRoute(route);
        }
      });
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _gatewaySnapshot = ValueNotifier<_GatewaySnapshot>(_currentSnapshot());
    widget.bubbles?.addListener(_syncBubbleNavigation);
    widget.chatController.addListener(_onChatChanged);
    _listenForSharedContent();
    _listenToAssistant();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncHistory();
    });
    _updateForeground();
    unawaited(_attachGateway(widget.gateway));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _syncVisibility();
    _updateForeground();
    if (state == AppLifecycleState.inactive) _publishDestinations();
  }

  void _updateForeground() {
    final state = WidgetsBinding.instance.lifecycleState;
    final assistant = widget.assistantController;
    final overlayOpen = _bubbleOpen || (assistant?.isOpen ?? false);
    final active = overlayOpen || state == null || isChatVisible(state);
    final suspendConnection =
        !isDesktop &&
        !overlayOpen &&
        !(assistant?.needsConnection ?? false) &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden);
    widget.chatController.setForeground(
      active: active,
      suspendConnection: suspendConnection,
    );
  }

  @override
  void didUpdateWidget(covariant ChatShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sharedContentReceiver != widget.sharedContentReceiver) {
      unawaited(_sharedContentSub?.cancel());
      _listenForSharedContent();
    }
    if (oldWidget.bubbles != widget.bubbles) {
      oldWidget.bubbles?.removeListener(_syncBubbleNavigation);
      widget.bubbles?.addListener(_syncBubbleNavigation);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncBubbleNavigation();
      });
    }
    if (oldWidget.assistantController != widget.assistantController) {
      oldWidget.assistantController
        ?..removeListener(_updateForeground)
        ..removeListener(_askAboutLive);
      unawaited(_assistantRequests?.cancel());
      _listenToAssistant();
    }
    if (oldWidget.chatController != widget.chatController) {
      oldWidget.chatController.removeListener(_onChatChanged);
      oldWidget.chatController.visibility.primary(null, foreground: false);
      widget.chatController.addListener(_onChatChanged);
      _syncVisibility();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncHistory();
      });
    }
    if (oldWidget.bubbles != widget.bubbles ||
        oldWidget.chatController != widget.chatController) {
      _updateForeground();
    }
    final next = _currentSnapshot();
    if (next != _gatewaySnapshot.value) {
      scheduleMicrotask(() {
        if (mounted) {
          _gatewaySnapshot.value = _currentSnapshot();
        }
      });
    }
    if (oldWidget.gateway.deviceId != widget.gateway.deviceId ||
        oldWidget.gateway.mailboxId != widget.gateway.mailboxId ||
        oldWidget.gateway.relayUri != widget.gateway.relayUri) {
      unawaited(_attachGateway(widget.gateway));
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.chatController.removeListener(_onChatChanged);
    widget.chatController.visibility.primary(null, foreground: false);
    widget.bubbles?.removeListener(_syncBubbleNavigation);
    widget.assistantController
      ?..removeListener(_updateForeground)
      ..removeListener(_askAboutLive);
    unawaited(_assistantRequests?.cancel());
    unawaited(_sharedContentSub?.cancel());
    unawaited(_bubbleShares.close());
    _destinationUpdate?.cancel();
    _removeBackEntries();
    _gatewaySnapshot.dispose();
    _selection.dispose();
    _searchFocus.dispose();
    for (final focus in _composerFocus.values) {
      focus.dispose();
    }
    unawaited(widget.chatController.detachGateway());
    super.dispose();
  }

  void _listenForSharedContent() {
    final receiver = widget.sharedContentReceiver;
    if (receiver == null) return;
    _sharedContentSub = receiver.sharedContent.listen(
      (content) {
        if (!mounted || content.isEmpty) return;
        Navigator.of(context).popUntil((route) => route.isFirst);
        if (_bubbleOpen && _bubbleShares.hasListener) {
          _bubbleShares.add(content);
          return;
        }
        _selectPage(() => widget.chatController.routeSharedContent(content));
      },
      onError: (Object error, StackTrace stackTrace) {
        if (!mounted) return;
        final message = error is SharedContentException
            ? error.message
            : 'Unable to read shared content.';
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      },
    );
  }

  void _listenToAssistant() {
    final assistant = widget.assistantController
      ?..addListener(_updateForeground)
      ..addListener(_askAboutLive);
    _assistantRequests = assistant?.appRequests.listen((request) {
      if (!mounted) return;
      final (:conversationId, :notice) = request;
      final chat = widget.chatController;
      Navigator.of(context).popUntil((route) => route.isFirst);
      _selectPage(
        conversationId == null
            ? chat.startNewConversation
            : () => chat.openConversation(conversationId),
      );
      if (notice == null) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(notice)));
    });
  }

  void _askAboutLive() {
    final assistant = widget.assistantController!;
    if (_asksAboutLive || !assistant.asksInApp) return;
    _asksAboutLive = true;
    unawaited(
      showLiveQuestion(
        context,
        assistant,
      ).whenComplete(() => _asksAboutLive = false),
    );
  }

  void _publishDestinations() {
    _destinationUpdate?.cancel();
    final receiver = widget.sharedContentReceiver;
    if (receiver == null || defaultTargetPlatform != TargetPlatform.iOS) return;
    final controller = widget.chatController;
    final drafts = controller.drafts;
    unawaited(
      receiver.publish([
        for (final chat in controller.conversations.take(100))
          (
            id: chat.id,
            title: resolveConversationDisplayTitle(chat),
            preview: chat.latestMessagePreview ?? '',
            draft: drafts.containsKey(chat.id),
          ),
      ]),
    );
  }

  _GatewaySnapshot _currentSnapshot() => (
    gateway: widget.gateway,
    connection: widget.chatController.connectionSnapshot,
  );

  void _onChatChanged() {
    if (defaultTargetPlatform == TargetPlatform.iOS &&
        widget.sharedContentReceiver != null &&
        !(_destinationUpdate?.isActive ?? false)) {
      _destinationUpdate = Timer(
        const Duration(seconds: 1),
        _publishDestinations,
      );
    }
    _syncVisibility();
    if (_gatewaySnapshot.value.connection !=
        widget.chatController.connectionSnapshot) {
      _gatewaySnapshot.value = _currentSnapshot();
    }
    _syncHistory();
  }

  Future<void> _attachGateway(PairedGateway gateway) {
    return widget.chatController.attachGateway(
      ChatGatewayTarget(
        relayUri: gateway.relayUri,
        mailboxId: gateway.mailboxId,
        deviceId: gateway.deviceId,
        deviceSecret: gateway.deviceSecret,
        pluginPublicKey: gateway.pluginPublicKey,
        relayPassword: gateway.relayPassword,
      ),
    );
  }

  bool get _bubbleOpen => widget.bubbles?.expanded ?? false;

  void _removeBackEntries() {
    _currentPage = null;
    _syncSidebarEntry(false);
    while (_entries.isNotEmpty) {
      _entries.remove(_entries.keys.first)!.remove();
    }
  }

  void _syncBubbleNavigation() {
    _updateForeground();
    if (_bubbleOpen) {
      _removeBackEntries();
      return;
    }
    _syncHistory();
    _syncSidebarEntry(_sidebar && !_defaultSplit);
  }

  void _syncHistory() {
    if (_bubbleOpen) return;
    final controller = widget.chatController;
    final previous = controller.previousPages;
    final pageChanged = _currentPage != controller.page;
    if (!pageChanged && previous.length == _entries.length) return;
    if (pageChanged) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _disposeUnusedComposerFocus();
        if (isUsingKeyboard) _focusComposer();
      });
    }
    _currentPage = controller.page;
    final pages = previous.toSet();
    for (final page
        in _entries.keys.where((p) => !pages.contains(p)).toList()) {
      _entries.remove(page)!.remove();
    }
    for (final page in previous) {
      if (_entries.containsKey(page)) continue;
      final entry = LocalHistoryEntry(
        onRemove: () {
          if (!mounted || _entries.remove(page) == null) return;
          FocusManager.instance.primaryFocus?.unfocus();
          controller.goBack();
        },
      );
      _entries[page] = entry;
      ModalRoute.of(context)!.addLocalHistoryEntry(entry);
    }
    _notifyBackAvailability();
  }

  void _notifyBackAvailability() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bubbleOpen || ModalRoute.isCurrentOf(context) != true) {
        return;
      }
      NavigationNotification(canHandlePop: Navigator.of(context).canPop())
          .dispatch(context);
    });
  }

  void _syncSidebarEntry(bool expanded) {
    if (!expanded || _bubbleOpen) {
      final entry = _sidebarEntry;
      _sidebarEntry = null;
      entry?.remove();
      if (entry != null) _notifyBackAvailability();
      return;
    }
    if (_sidebarEntry != null) return;
    final entry = LocalHistoryEntry(
      onRemove: () {
        if (!mounted || _sidebarEntry == null) return;
        _sidebarEntry = null;
        _selection.clear();
        setState(() => _sidebar = false);
        _notifyBackAvailability();
      },
    );
    _sidebarEntry = entry;
    ModalRoute.of(context)!.addLocalHistoryEntry(entry);
    _notifyBackAvailability();
  }

  void _disposeUnusedComposerFocus() {
    final page = widget.chatController.page;
    _composerFocus.removeWhere((other, focus) {
      // A page that is still sliding away keeps its composer.
      if (other == page || focus.parent != null) return false;
      focus.dispose();
      return true;
    });
  }

  void _focusComposer() {
    if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
    final focus = _composerFocus[widget.chatController.page];
    if (focus != null && focus.parent != null && focus.canRequestFocus) {
      focus.requestFocus();
    } else {
      _searchFocus.unfocus();
    }
  }

  void _focusComposerAfterFrame() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _focusComposer());

  bool get _listOpen => _phone ? _listRoute?.isActive ?? false : _sidebar;

  bool get _listDismissible => _listOpen && (_phone || !_defaultSplit);

  bool get _listCoversChat => _listDismissible && (_phone || isDesktop);

  void _setSidebar({required bool open, bool focusSearch = true}) {
    if (!isUsingKeyboard) FocusManager.instance.primaryFocus?.unfocus();
    if (!open) _selection.clear();
    setState(() => _sidebar = open);
    _syncSidebarEntry(open && (!isDesktop || !_defaultSplit));
    if (!isUsingKeyboard) return;
    if (!open) {
      _focusComposerAfterFrame();
    } else if (focusSearch) {
      _searchFocus.requestFocus();
    }
  }

  void _dismissSidebar() => _setSidebar(open: false);

  void _closeList() {
    if (!_phone) return _dismissSidebar();
    Navigator.of(context).pop();
    _focusComposerAfterFrame();
  }

  void _toggleList() {
    if (_listOpen) return _closeList();
    if (_phone) return _openConversations(context);
    _setSidebar(open: true, focusSearch: !_defaultSplit);
  }

  void _focusSearch() {
    if (!_listOpen) return _openConversations(context);
    _searchFocus.requestFocus();
    if (_searchFocus.context case final field?) {
      Actions.maybeInvoke(
        field,
        const SelectAllTextIntent(SelectionChangedCause.keyboard),
      );
    }
  }

  void _selectPage(VoidCallback open) {
    final previous = widget.chatController.page;
    open();
    if (_listCoversChat) {
      _closeList();
    } else if (widget.chatController.page == previous) {
      _focusComposer();
    }
  }

  void _openRecentChat(int index) {
    final controller = widget.chatController;
    final chat = controller.conversations.elementAtOrNull(index);
    if (chat == null) return;
    _selectPage(() => controller.openConversation(chat.id));
  }

  void _cycle(int step) {
    const search = 0;
    const inbox = 1;
    const firstChat = 2;
    final controller = widget.chatController;
    final chats = controller.conversations;
    final activeId = controller.activeConversationId;
    final active = chats.indexWhere((chat) => chat.id == activeId);
    final int current;
    if (_searchFocus.hasFocus) {
      current = search;
    } else if (controller.showingInbox) {
      current = inbox;
    } else if (active >= 0) {
      current = firstChat + active;
    } else {
      // An unlisted chat sits between the inbox and the most recent chat.
      current = step > 0 ? inbox : firstChat;
    }
    switch ((current + step) % (firstChat + chats.length)) {
      case search:
        _focusSearch();
      case inbox:
        _selectPage(controller.openInbox);
      case final next:
        _openRecentChat(next - firstChat);
    }
  }

  Map<ShortcutActivator, VoidCallback> _shortcuts() {
    final controller = widget.chatController;
    void startChat() => _selectPage(controller.startNewConversation);
    void next() => _cycle(1);
    void previous() => _cycle(-1);
    return {
      appShortcut(LogicalKeyboardKey.keyL): _focusSearch,
      appShortcut(LogicalKeyboardKey.keyK): _toggleList,
      appShortcut(LogicalKeyboardKey.keyT): startChat,
      appShortcut(LogicalKeyboardKey.digit0): () =>
          _selectPage(controller.openInbox),
      for (final (index, key) in _recentChatKeys.indexed)
        appShortcut(key): () => _openRecentChat(index),
      if (usesCommandKey) ...{
        // Apple platforms can report the shifted or the unshifted character.
        appShortcut(LogicalKeyboardKey.bracketRight, shift: true): next,
        appShortcut(LogicalKeyboardKey.braceRight, shift: true): next,
        appShortcut(LogicalKeyboardKey.bracketLeft, shift: true): previous,
        appShortcut(LogicalKeyboardKey.braceLeft, shift: true): previous,
      } else ...{
        appShortcut(LogicalKeyboardKey.keyF): _focusSearch,
        appShortcut(LogicalKeyboardKey.keyN): startChat,
        appShortcut(LogicalKeyboardKey.tab): next,
        appShortcut(LogicalKeyboardKey.tab, shift: true): previous,
      },
      appShortcut(LogicalKeyboardKey.comma): () => _openSettings(context),
      const SingleActivator(
        LogicalKeyboardKey.escape,
        includeRepeats: false,
      ): () {
        if (_listDismissible) {
          _closeList();
        } else if (_searchFocus.hasFocus) {
          _focusComposer();
        }
      },
    };
  }

  void _openConversations(BuildContext context, {bool animated = true}) {
    if (!_phone) {
      _setSidebar(open: true);
      return;
    }
    if (_listRoute != null) return;
    FocusManager.instance.primaryFocus?.unfocus();
    final duration = animated && !MediaQuery.disableAnimationsOf(context)
        ? ChatWorkspace.sidebarDuration
        : Duration.zero;
    final route = PageRouteBuilder<void>(
      transitionDuration: duration,
      reverseTransitionDuration: duration,
      pageBuilder: (context, _, _) => KeyboardShortcuts(
        bindings: _shortcuts(),
        child: _conversations(context, sidebar: false),
      ),
      transitionsBuilder: (_, animation, _, child) => SlideTransition(
        position: animation.drive(
          Tween(
            begin: const Offset(-1, 0),
            end: Offset.zero,
          ).chain(CurveTween(curve: Curves.easeInOutCubic)),
        ),
        child: child,
      ),
    );
    _listRoute = route;
    unawaited(
      Navigator.of(context).push(route).whenComplete(() {
        if (_listRoute == route) _listRoute = null;
        // Unfolding moves the list and what is picked to the sidebar.
        if (mounted && _phone) _selection.clear();
      }),
    );
    if (!isUsingKeyboard) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _listRoute == route) _searchFocus.requestFocus();
    });
  }

  Widget _conversations(BuildContext context, {required bool sidebar}) {
    void select(VoidCallback open) {
      if (isDesktop) return _selectPage(open);
      FocusScope.of(context).unfocus();
      open();
      if (!sidebar) Navigator.of(context).pop();
    }

    final controller = widget.chatController;
    return ConversationsScreen(
      chatController: controller,
      searchFocus: _searchFocus,
      selection: _selection,
      onOpenInbox: () => select(controller.openInbox),
      onSelectConversation: (id, {messageId}) =>
          select(() => controller.openConversation(id, messageId: messageId)),
      onStartNewConversation: () => select(controller.startNewConversation),
      onOpenSettings: () => _openSettings(context),
      onCloseMenu: sidebar
          ? _dismissSidebar
          : () => Navigator.of(context).pop(),
      layout: !sidebar
          ? ConversationListLayout.page
          : isDesktop && !_defaultSplit
          ? ConversationListLayout.overlay
          : ConversationListLayout.sidebar,
    );
  }

  void _popToRootThen(BuildContext routeContext, VoidCallback action) {
    Navigator.of(routeContext).popUntil((route) => route.isFirst);
    action();
  }

  void _openSettings(BuildContext context) {
    Widget settings(BuildContext routeContext) =>
        ValueListenableBuilder<_GatewaySnapshot>(
          valueListenable: _gatewaySnapshot,
          builder: (context, snapshot, _) => SettingsScreen(
            bubbles: widget.bubbles,
            assistant: widget.assistant,
            appearanceController: widget.appearanceController,
            gateway: snapshot.gateway,
            connection: snapshot.connection,
            onCheckConnection: () {
              widget.onCheckConnection();
              unawaited(widget.chatController.reconnectNow());
            },
            onPairDifferentGateway: () =>
                _popToRootThen(routeContext, widget.onPairDifferentGateway),
            onUnpair: () => _popToRootThen(routeContext, widget.onUnpair),
          ),
        );
    Widget page(BuildContext routeContext) {
      void close() => Navigator.of(routeContext).pop();
      return KeyboardShortcuts(
        bindings: {
          appShortcut(LogicalKeyboardKey.comma): close,
          const SingleActivator(LogicalKeyboardKey.escape): close,
        },
        child: settings(routeContext),
      );
    }

    if (isDesktop) {
      showDialog<void>(context: context, builder: page);
    } else {
      Navigator.of(context).push(MaterialPageRoute<void>(builder: page));
    }
  }

  @override
  Widget build(BuildContext context) {
    final workspace = ChatWorkspace(
      sidebar: _conversations(context, sidebar: true),
      showSidebar: _sidebar,
      onDismissSidebar: _dismissSidebar,
      child: VisibleChatBuilder(
        listenable: widget.chatController.activePaneChanges,
        builder: (context) {
          final controller = widget.chatController;
          final pane = ChatDraftScope(
            key: ObjectKey(controller.page),
            page: controller.page,
            composerFocus: _composerFocus.putIfAbsent(
              controller.page,
              FocusNode.new,
            ),
            child: _buildPane(context),
          );
          if (isDesktop) return pane;
          return FloatingChatControls(
            onOpenMenu: () => _openConversations(context),
            onStartNewConversation: pane.child is NewConversationScreen
                ? null
                : controller.startNewConversation,
            hidden:
                pane.child is ConversationScreen &&
                ChatTopBar.compactInput(
                  MediaQuery.of(context),
                  hasPrompt: controller.activePrompt != null,
                ),
            child: _ChatPageStack(
              depth: controller.previousPages.length,
              previous: controller.previousPages.lastOrNull,
              child: pane,
            ),
          );
        },
      ),
    );
    final bubbles = widget.bubbles;
    if (bubbles != null) {
      Widget layer([ChatController? assistantChat]) => BubbleLayer(
        key: ValueKey(widget.gateway.deviceId),
        controller: bubbles,
        primary: widget.chatController,
        sharedContent: _bubbleShares.stream,
        assistantChat: assistantChat,
        child: KeyboardShortcuts(bindings: _shortcuts(), child: workspace),
      );
      final assistant = widget.assistantController;
      final ports = widget.assistant;
      if (assistant == null || ports == null) return layer();
      return AssistantLayer(
        controller: assistant,
        primary: widget.chatController,
        bubble: ports.bubble,
        onOpenList: () => _openConversations(context, animated: false),
        builder: layer,
      );
    }
    return KeyboardShortcuts(
      bindings: _shortcuts(),
      child: NoticeHost(
        key: ObjectKey(widget.chatController),
        showingChat: !isDesktop || !_sidebar || _defaultSplit,
        controller: widget.chatController,
        child: workspace,
      ),
    );
  }

  Widget _buildPane(BuildContext context) {
    final controller = widget.chatController;
    if (controller.showingInbox) {
      return InboxScreen(
        cards: controller.inboxCards,
        now: controller.now(),
        onOpenMenu: () => _openConversations(context),
        onStartNewConversation: controller.startNewConversation,
        onOpenCard: controller.openInboxCard,
        onRead: (throughId) => unawaited(controller.markInboxRead(throughId)),
      );
    }
    final activeId = controller.activeConversationId;
    final card = controller.activeInboxCard;
    if (activeId == null && card == null) {
      return NewConversationScreen(
        now: widget.chatController.now(),
        recentConversations: widget.chatController.conversations,
        slashCommands: widget.chatController.slashCommands,
        connectionSnapshot: widget.chatController.connectionSnapshot,
        onOpenMenu: () => _openConversations(context),
        onOpenConversation: widget.chatController.openConversation,
        onSubmitMessage: widget.chatController.submitMessage,
        composerError: widget.chatController.composerError,
      );
    }

    return ConversationScreen.fromController(
      controller: controller,
      onOpenMenu: () => _openConversations(context),
    );
  }
}

class _ChatPageStack extends StatefulWidget {
  const new({required this.depth, required this.previous, required this.child});

  final int depth;
  final ChatPage? previous;
  final ChatDraftScope child;

  @override
  State<_ChatPageStack> createState() => _ChatPageStackState();
}

class _ChatPageStackState extends State<_ChatPageStack>
    with SingleTickerProviderStateMixin {
  late final _controller = AnimationController(
    vsync: this,
    duration: ChatWorkspace.sidebarDuration,
  );
  late final Animation<double> _progress = _controller.drive(
    CurveTween(curve: Curves.easeInOutCubic),
  );
  ChatDraftScope? _outgoing;
  bool _popping = false;

  @override
  void didUpdateWidget(_ChatPageStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.child.page == oldWidget.child.page) return;
    final pop = widget.depth < oldWidget.depth;
    final push = widget.previous == oldWidget.child.page;
    if ((!push && !pop) || MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _outgoing = null;
      return;
    }
    final reversing = _outgoing?.page == widget.child.page && pop != _popping;
    _outgoing = oldWidget.child;
    _popping = pop;
    final transition = pop
        ? _controller.reverse(from: reversing ? null : 1)
        : _controller.forward(from: reversing ? null : 0);
    unawaited(
      transition.then((_) {
        if (mounted) setState(() => _outgoing = null);
      }),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Widget _layer(ChatDraftScope pane, {required bool front}) {
    final leaving = pane == _outgoing;
    return CupertinoPageTransition(
      key: pane.key,
      primaryRouteAnimation: front && _outgoing != null
          ? _progress
          : kAlwaysCompleteAnimation,
      secondaryRouteAnimation: front ? kAlwaysDismissedAnimation : _progress,
      linearTransition: true,
      child: ExcludeSemantics(
        excluding: leaving,
        child: ExcludeFocus(excluding: leaving, child: pane),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final outgoing = _outgoing;
    return ClipRect(
      child: IgnorePointer(
        ignoring: outgoing != null,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (outgoing != null && !_popping) _layer(outgoing, front: false),
            _layer(widget.child, front: outgoing == null || !_popping),
            if (outgoing != null && _popping) _layer(outgoing, front: true),
          ],
        ),
      ),
    );
  }
}

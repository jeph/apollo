import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_widgets.dart';
import 'package:apollo/chat/presentation/attachments/attachment_card.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/markdown/progressive_column.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:apollo/chat/presentation/sidebar_reflow.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_card_view.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

class ConversationScreen extends StatefulWidget {
  const new({
    required this.conversation,
    required this.timeline,
    required this.isWorking,
    required this.onOpenMenu,
    required this.onStartNewConversation,
    required this.onSubmitMessage,
    required this.now,
    this.inboxCard,
    this.connectionSnapshot = const ChatConnectionSnapshot.connected(),
    this.streamingText,
    this.liveActivitySteps,
    this.slashCommands = const [],
    this.activePrompt,
    this.laterPromptCount = 0,
    this.isRespondingToPrompt = false,
    this.promptError,
    this.failedTurn,
    this.isStopping = false,
    this.isFetchingMessages = false,
    this.isLoadingOlderHistory = false,
    this.canLoadOlderHistory = false,
    this.onLoadOlderHistory,
    this.reachesNewest = true,
    this.isLoadingNewerHistory = false,
    this.onLoadNewerHistory,
    this.onJumpToNewest,
    this.onStopTurn,
    this.onRespondToPrompt,
    this.onRetryOutboxMessage,
    this.onRetryFailedTurn,
    this.composerError,
    this.pendingMessages = const [],
    this.onTakeQueuedMessage,
    this.loadActivitySteps,
    this.onBottomChanged,
    this.focus,
    this.isLocatingFocus = false,
    this.hugsMessages = false,
    super.key,
  });

  factory fromController({
    required ChatController controller,
    required VoidCallback? onOpenMenu,
    Future<bool> Function(String promptId, ChatPromptResponse response)?
    onRespondToPrompt,
    Future<void> Function(String clientMessageId)? onRetryOutboxMessage,
    Future<void> Function()? onRetryFailedTurn,
    bool hugsMessages = false,
  }) {
    final card = controller.activeInboxCard;
    final page = controller.page;
    return ConversationScreen(
      key: ValueKey<Object?>(controller.activeConversationId ?? card?.cardId),
      inboxCard: card,
      now: controller.now(),
      conversation: controller.activeConversation,
      timeline: controller.activeTimeline,
      onBottomChanged: (atBottom) =>
          controller.setAtBottom(page, atBottom: atBottom),
      connectionSnapshot: controller.connectionSnapshot,
      streamingText: controller.activeStreamingText,
      liveActivitySteps: controller.activeLiveActivitySteps,
      slashCommands: controller.slashCommands,
      activePrompt: controller.activePrompt,
      laterPromptCount: controller.laterPromptCount,
      isRespondingToPrompt: controller.isActivePromptResponding,
      promptError: controller.promptError,
      failedTurn: controller.activeFailedTurn,
      isWorking: controller.isActiveConversationWorking,
      isStopping: controller.isActiveConversationStopping,
      isFetchingMessages: controller.isFetchingMessages,
      isLoadingOlderHistory: controller.isLoadingOlderHistory,
      canLoadOlderHistory: controller.canLoadOlderHistory,
      onLoadOlderHistory: controller.loadOlderHistory,
      reachesNewest: controller.reachesNewest,
      isLoadingNewerHistory: controller.isLoadingNewerHistory,
      onLoadNewerHistory: controller.loadNewerHistory,
      onJumpToNewest: controller.jumpToNewest,
      onOpenMenu: onOpenMenu,
      onStartNewConversation: controller.startNewConversation,
      onSubmitMessage: controller.submitMessage,
      onStopTurn: () async {
        await controller.stopActiveTurn();
      },
      onRespondToPrompt: onRespondToPrompt ?? controller.respondToPrompt,
      onRetryOutboxMessage:
          onRetryOutboxMessage ?? controller.retryOutboxMessage,
      onRetryFailedTurn: onRetryFailedTurn ?? controller.retryActiveFailedTurn,
      composerError: controller.composerError,
      pendingMessages: controller.activePendingMessages,
      onTakeQueuedMessage: controller.takeQueuedMessage,
      loadActivitySteps: controller.loadActivitySteps,
      focus: controller.focus,
      isLocatingFocus: controller.isLocatingFocus,
      hugsMessages: hugsMessages,
    );
  }

  final Conversation? conversation;
  final ValueChanged<bool>? onBottomChanged;
  final InboxCard? inboxCard;
  final DateTime now;
  final List<ChatTimelineEntry> timeline;
  final ChatConnectionSnapshot connectionSnapshot;
  final ValueListenable<String>? streamingText;
  final ValueListenable<List<ActivityStep>>? liveActivitySteps;
  final List<SlashCommand> slashCommands;
  final ChatActivePrompt? activePrompt;
  final int laterPromptCount;
  final bool isRespondingToPrompt;
  final String? promptError;
  final FailedTurnState? failedTurn;
  final bool isWorking;
  final bool isStopping;
  final bool isFetchingMessages;
  final bool isLoadingOlderHistory;
  final bool canLoadOlderHistory;
  final Future<void> Function()? onLoadOlderHistory;
  final bool reachesNewest;
  final bool isLoadingNewerHistory;
  final Future<void> Function()? onLoadNewerHistory;
  final Future<void> Function()? onJumpToNewest;
  final VoidCallback? onOpenMenu;
  final VoidCallback onStartNewConversation;
  final SubmitChatMessage onSubmitMessage;
  final Future<void> Function()? onStopTurn;
  final Future<bool> Function(String promptId, ChatPromptResponse response)?
  onRespondToPrompt;
  final Future<void> Function(String clientMessageId)? onRetryOutboxMessage;
  final Future<void> Function()? onRetryFailedTurn;
  final String? composerError;
  final List<PendingChatMessage> pendingMessages;
  final TakeQueuedMessage? onTakeQueuedMessage;
  final LoadActivitySteps? loadActivitySteps;
  final MessageFocus? focus;
  final bool isLocatingFocus;

  /// Makes the conversation only as tall as its messages instead of filling the
  /// space it gets, and leaves the composer to the parent.
  final bool hugsMessages;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen>
    with SingleTickerProviderStateMixin {
  static const double _loadThreshold = 120;
  static const _focusHighlightDuration = Duration(milliseconds: 2800);

  /// Long enough that a tap meant for the prompt before can't answer the next.
  static const _promptPause = Duration(seconds: 1);

  final _scrollController = _HistoryScrollController();
  late final ValueNotifier<bool> _showJumpButton;
  bool _scrollScheduled = false;
  bool _olderLoadInFlight = false;
  bool _newerLoadInFlight = false;
  bool _newerLoadAttempted = false;
  Object? _pendingJump;
  final GlobalKey<State<StatefulWidget>> _timelineKey = GlobalKey();
  // A kept row has no place in the list, which breaks the order of a selection
  // that spans several messages. Only desktop has those.
  final RetainedMarkdown? _retainedReplies = isDesktop
      ? null
      : RetainedMarkdown();
  bool _savedWhileFilling = false;
  double? _loadingOffset;
  ChatActivePrompt? _interruptedPrompt;
  Timer? _promptPauseTimer;
  late final AnimationController _focusFade;

  bool get _inOverlay => widget.onOpenMenu == null;

  _RenderTopAlignedSliver? get _timeline =>
      _timelineKey.currentContext?.findRenderObject()
          as _RenderTopAlignedSliver?;

  _HistorySliver? get _list =>
      (_timeline?.child as RenderSliverPadding?)?.child as _HistorySliver?;

  @override
  void initState() {
    super.initState();
    _focusFade = AnimationController(
      vsync: this,
      duration: _focusHighlightDuration,
    );
    if (widget.focus != null) _focusFade.forward();
    _showJumpButton = ValueNotifier(!widget.reachesNewest)
      ..addListener(_reportPosition);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reportPosition();
    });
  }

  @override
  void didUpdateWidget(covariant ConversationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedConversation =
        widget.conversation?.id != oldWidget.conversation?.id;
    if (switchedConversation || widget.activePrompt != null) {
      _interruptedPrompt = null;
    } else if (widget.connectionSnapshot.isUnreachable) {
      _interruptedPrompt ??= oldWidget.activePrompt;
    }
    final lastPromptId = oldWidget.activePrompt?.promptId;
    if (!switchedConversation &&
        lastPromptId != null &&
        lastPromptId != widget.activePrompt?.promptId) {
      _pausePrompts();
    }
    final newestChanged =
        widget.timeline.lastOrNull?.stableKey !=
        oldWidget.timeline.lastOrNull?.stableKey;
    if (newestChanged) _newerLoadAttempted = false;
    if (!widget.reachesNewest || !oldWidget.reachesNewest) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _updateNewestEnd());
    }
    if (switchedConversation) {
      _olderLoadInFlight = false;
      _newerLoadInFlight = false;
      _pendingJump = null;
      _loadingOffset = null;
      return;
    }
    if (widget.focus != null && widget.focus != oldWidget.focus) {
      _pendingJump = null;
      _loadingOffset = null;
      _focusFade.forward(from: 0);
      return;
    }
    if (oldWidget.timeline.isEmpty) return;

    if (oldWidget.isLoadingOlderHistory &&
        !widget.isLoadingOlderHistory &&
        _scrollController.hasClients) {
      _loadingOffset = _scrollController.offset;
    }
    if (!oldWidget.reachesNewest && (newestChanged || widget.reachesNewest)) {
      _loadingOffset = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _scrollController.stopAnimating();
      });
    }
    if (_didPrependTimeline(oldWidget.timeline, widget.timeline)) {
      final offset = _loadingOffset;
      _loadingOffset = null;
      if (offset != null &&
          _scrollController.hasClients &&
          _scrollController.offset < offset) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _scrollController.hasClients) {
            _scrollController.jumpTo(offset);
          }
        });
      }
      return;
    }
    if (widget.hugsMessages && _askedSince(oldWidget)) {
      _scheduleScrollToBottom();
      return;
    }
    if (!_isAtBottom()) _list?.keepReadingPosition();
  }

  void _pausePrompts() {
    _promptPauseTimer?.cancel();
    _promptPauseTimer = Timer(
      _promptPause,
      () => setState(() => _promptPauseTimer = null),
    );
  }

  bool _askedSince(ConversationScreen oldWidget) {
    final last = widget.timeline.lastOrNull;
    return last?.stableKey != oldWidget.timeline.lastOrNull?.stableKey &&
        switch (last) {
          OutboxMessageEntry() => true,
          PersistedMessageEntry(:final message) =>
            message.role == ChatMessageRole.user,
          null => false,
        };
  }

  @override
  void dispose() {
    _promptPauseTimer?.cancel();
    _focusFade.dispose();
    _scrollController.dispose();
    _showJumpButton.dispose();
    super.dispose();
  }

  void _reportPosition() => widget.onBottomChanged?.call(_isAtBottom());

  bool _isAtBottom() {
    return widget.reachesNewest &&
        (!_scrollController.hasClients ||
            _scrollController.position.extentBefore == 0);
  }

  void _updateNewestEnd() {
    if (!mounted || !_scrollController.hasClients) return;
    _showJumpButton.value = !_isAtBottom();
    final position = _scrollController.position;
    if (position.maxScrollExtent > position.minScrollExtent) return;
    _triggerLoadNewerHistory();
  }

  void _scheduleScrollToBottom() {
    if (_scrollScheduled) {
      return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      _scrollToBottom();
    });
  }

  void _scrollToBottom() {
    if (!mounted || !_scrollController.hasClients) {
      return;
    }
    final position = _scrollController.position;
    if (position.pixels != position.minScrollExtent) {
      _scrollController.jumpTo(position.minScrollExtent);
    }
  }

  void _savePosition(_ConversationRows rows, _HistoryKey key, double offset) {
    PageStorage.maybeOf(context)?.writeState(
      context,
      widget.reachesNewest && offset > 0 ? _list?.bookmark(rows, offset) : null,
      identifier: key,
    );
    _savedWhileFilling = _list?.isFilling ?? false;
  }

  void _savePositionAfterLayout(_ConversationRows rows, _HistoryKey key) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scrollController.hasClients) {
        _savePosition(rows, key, _scrollController.position.extentBefore);
      }
    });
  }

  bool _handleScrollNotification(
    ScrollNotification notification,
    _ConversationRows rows,
    _HistoryKey? key,
  ) {
    if (notification.depth != 0) return false;
    final metrics = notification.metrics;
    _showJumpButton.value = !_isAtBottom();
    if (notification is ScrollEndNotification && key != null) {
      final layingOut =
          WidgetsBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks;
      if (layingOut) {
        _savePositionAfterLayout(rows, key);
      } else {
        _savePosition(rows, key, metrics.extentBefore);
      }
    }
    if (notification is ScrollStartNotification) {
      _newerLoadAttempted = false;
      if (notification.dragDetails != null) _loadingOffset = null;
    }
    final delta = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta) => scrollDelta ?? 0.0,
      OverscrollNotification(:final overscroll) => overscroll,
      _ => 0.0,
    };
    if (delta > 0 && metrics.extentAfter <= _loadThreshold) {
      _triggerLoadOlderHistory();
    }
    if (delta < 0 && metrics.extentBefore <= _loadThreshold) {
      _triggerLoadNewerHistory();
    }
    return false;
  }

  void _triggerLoadOlderHistory() {
    final callback = widget.onLoadOlderHistory;
    if (callback == null ||
        _olderLoadInFlight ||
        widget.isLoadingOlderHistory ||
        !widget.canLoadOlderHistory) {
      return;
    }
    _olderLoadInFlight = true;
    unawaited(
      callback().whenComplete(() {
        _olderLoadInFlight = false;
      }),
    );
  }

  void _triggerLoadNewerHistory() {
    final callback = widget.onLoadNewerHistory;
    if (callback == null ||
        widget.reachesNewest ||
        widget.isLoadingNewerHistory ||
        _newerLoadInFlight ||
        _newerLoadAttempted) {
      return;
    }
    _newerLoadInFlight = true;
    _newerLoadAttempted = true;
    unawaited(
      callback().whenComplete(() {
        _newerLoadInFlight = false;
        _updateNewestEnd();
      }),
    );
  }

  void _jumpToNewest(Future<void> Function() loadNewest) {
    if (_pendingJump != null) return;
    final jump = _pendingJump = Object();
    unawaited(
      loadNewest().whenComplete(() {
        if (!mounted) return;
        WidgetsBinding.instance
          ..addPostFrameCallback((_) {
            if (_pendingJump != jump) return;
            _pendingJump = null;
            _scrollToBottom();
          })
          ..ensureVisualUpdate();
      }),
    );
  }

  Future<bool> _handleSubmitMessage(
    String text, {
    required List<OutgoingAttachment> attachments,
  }) async {
    final accepted = await widget.onSubmitMessage(
      text,
      attachments: attachments,
    );
    if (accepted && mounted) {
      _scheduleScrollToBottom();
    }
    return accepted;
  }

  bool _isFocused(ChatTimelineEntry entry) {
    final focus = widget.focus;
    return focus != null &&
        entry is PersistedMessageEntry &&
        entry.message.serverMessageId == focus.serverMessageId;
  }

  int? _focusIndex(_ConversationRows rows) {
    final index = widget.timeline.lastIndexWhere(_isFocused);
    if (index < 0) return null;
    final entry = widget.timeline[index];
    return rows.findIndex(
      _MessageKey(entry.stableKey, widget.timeline.length - 1 - index),
    );
  }

  Widget _buildRow(_ConversationListRow row) {
    return switch (row) {
      _OlderHistoryRow() => _olderHistoryIndicator,
      _InboxSeedRow(:final card) => Column(
        key: _inboxSeedKey,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InboxDayHeader(createdAt: card.createdAt, now: widget.now),
          InboxCardView(card: card),
        ],
      ),
      _UsageLimitRow() => Padding(
        padding: const EdgeInsets.only(top: 14),
        child: Row(
          children: [
            Icon(
              Icons.error_outline_rounded,
              size: 18,
              color: context.apolloColors.alert,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                'Stopped · usage limit',
                style: ApolloTypography.caption(context.apolloColors),
              ),
            ),
          ],
        ),
      ),
      _TimelineEntryRow() => _TimelineItem(
        key: _MessageKey(row.entry.stableKey, row.fromEnd),
        entry: row.entry,
        isFirst: row.isFirst,
        showDaySeparator: row.showDaySeparator && !widget.hugsMessages,
        onRetryOutboxMessage: widget.connectionSnapshot.isRelayUnreachable
            ? null
            : widget.onRetryOutboxMessage,
        loadActivitySteps: widget.loadActivitySteps,
        highlight: _isFocused(row.entry) ? _focusFade : null,
      ),
      _LiveActivityTailRow(:final steps, :final activePrompt, :final isFirst) =>
        Padding(
          key: _liveActivityKey,
          padding: EdgeInsets.only(top: isFirst ? 0 : 12),
          child: SelectionContainer.disabled(
            child: LiveActivityLine(
              key: PageStorageKey(widget.conversation?.id),
              steps: steps ?? noLiveActivitySteps,
              activePrompt: activePrompt,
            ),
          ),
        ),
      _StreamingTailRow(:final streamingText, :final isFirst) => Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : 12),
        child: VisibleChatBuilder(
          key: ValueKey((widget.conversation?.id, streamingText)),
          listenable: streamingText,
          builder: (context) => ApolloMarkdownBody(
            key: const ValueKey<String>('streaming-reply'),
            data: streamingText.value,
            selectable: false,
            streaming: true,
            streamGeneration: streamingText is StreamingTextNotifier
                ? streamingText.generation
                : null,
          ),
        ),
      ),
      _FailedTurnTailRow(
        :final failedTurn,
        :final showFallbackError,
        :final isFirst,
      ) =>
        Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 14),
          child: _FailedTurnRetrySection(
            failedTurn: failedTurn,
            showFallbackError: showFallbackError,
            onRetry: widget.connectionSnapshot.isRelayUnreachable
                ? null
                : widget.onRetryFailedTurn,
          ),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final rows = _buildConversationRows(
      timeline: widget.timeline,
      seed: widget.canLoadOlderHistory || widget.isLoadingOlderHistory
          ? null
          : widget.inboxCard,
      streamingText: widget.streamingText,
      liveActivitySteps: widget.liveActivitySteps,
      activePrompt: widget.activePrompt,
      failedTurn: widget.failedTurn,
      isWorking: widget.isWorking,
      isLoadingOlderHistory: widget.isLoadingOlderHistory,
      reachesNewest: widget.reachesNewest,
    );

    final onOpenMenu = widget.onOpenMenu;
    if (onOpenMenu == null) {
      return Padding(
        padding: EdgeInsets.only(top: widget.hugsMessages ? 0 : 16),
        child: _buildBody(rows),
      );
    }

    final name = widget.conversation?.title?.trim() ?? '';
    final card = widget.inboxCard;
    final title = card != null && name.isEmpty
        ? card.displayTitle
        : resolveConversationDisplayTitle(widget.conversation);
    final media = MediaQuery.of(context);
    final compactInput = ChatTopBar.compactInput(
      media,
      hasPrompt: widget.activePrompt != null,
    );
    return Scaffold(
      body: ChatPane(
        header: compactInput
            ? SizedBox(height: media.padding.top)
            : ChatTopBar(
                onOpenMenu: onOpenMenu,
                title: title,
                onStartNewConversation: widget.onStartNewConversation,
              ),
        child: _buildBody(rows, compactInput: compactInput),
      ),
    );
  }

  Widget _buildBody(_ConversationRows rows, {bool compactInput = false}) {
    final thread = _buildThread(rows, compactInput: compactInput);
    if (widget.hugsMessages) return thread;
    return ChatConnectionOverlay(
      snapshot: widget.connectionSnapshot,
      now: widget.now,
      child: thread,
    );
  }

  MainAxisSize get _columnSize =>
      widget.hugsMessages ? MainAxisSize.min : MainAxisSize.max;

  FlexFit get _threadFit => widget.hugsMessages ? FlexFit.loose : FlexFit.tight;

  Widget _buildThread(_ConversationRows rows, {required bool compactInput}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final sidebar = SidebarLayout.maybeOf(context);
        final withThread =
            availableHeight - math.min(48.0, availableHeight * 0.25);
        final maxPanelHeight = compactInput
            ? availableHeight
            : widget.hugsMessages
            ? withThread
            : math.min<double>(
                withThread,
                math.max<double>(availableHeight * 0.72, 380),
              );
        return Column(
          mainAxisSize: _columnSize,
          children: [
            Flexible(
              fit: _threadFit,
              child: _buildTimeline(
                rows,
                sidebar == null
                    ? constraints.maxWidth
                    : ChatColumn.paneContentWidth(sidebar.settledPaneWidth),
                sidebarOpen: sidebar?.open,
              ),
            ),
            ChatColumn(child: _buildBottomPanel(maxPanelHeight)),
          ],
        );
      },
    );
  }

  Widget _buildTimeline(
    _ConversationRows rows,
    double width, {
    required bool? sidebarOpen,
  }) {
    if (widget.isLocatingFocus) {
      return const Center(child: _olderHistoryIndicator);
    }
    if (widget.hugsMessages && rows.isEmpty) {
      return widget.isFetchingMessages
          ? const _HistoryLoadingIndicator(
              key: ValueKey<String>('fetching-messages'),
            )
          : const SizedBox.shrink();
    }
    final inset = ChatColumn.gutter(width) + 20;
    final key = switch (widget.timeline.firstOrNull) {
      PersistedMessageEntry(:final message) => _HistoryKey((
        message.conversationId,
        _inOverlay,
      )),
      _ => null,
    };
    final focus = widget.focus;
    final listKey = focus == null ? key : ObjectKey(focus);
    final jumpToNewest = widget.reachesNewest ? null : widget.onJumpToNewest;
    final history = CustomScrollView(
      key: listKey,
      controller: _scrollController,
      physics: widget.reachesNewest
          ? null
          : const AlwaysScrollableScrollPhysics(),
      reverse: true,
      shrinkWrap: widget.hugsMessages,
      slivers: [
        _TopAlignedSliver(
          key: _timelineKey,
          fillsViewport: !widget.hugsMessages,
          sliver: SliverPadding(
            padding: EdgeInsets.fromLTRB(
              inset,
              _inOverlay ? 0 : 10,
              inset,
              widget.hugsMessages ? 8 : 16,
            ),
            sliver: _HistoryList(
              key: listKey,
              rows: rows,
              reveal: focus == null ? null : _focusIndex(rows),
              reachesNewest: widget.reachesNewest,
              spaceBelow: () => _timeline?.geometry?.paintOrigin ?? 0,
              isStreaming: widget.streamingText != null,
              delegate: SliverChildBuilderDelegate(
                (context, index) {
                  final row = _buildRow(rows[rows.length - 1 - index]);
                  return isDesktop
                      ? _SelectableRow(key: row.key, child: row)
                      : row;
                },
                childCount: rows.length,
                findChildIndexCallback: rows.findIndex,
              ),
            ),
          ),
        ),
      ],
    );
    final list = NotificationListener<ActivityResizeNotification>(
      onNotification: (event) {
        _timeline?.adjustForActivity(event.heightChange);
        if (key != null) _savePositionAfterLayout(rows, key);
        return true;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) => _handleScrollNotification(event, rows, key),
        child: ScrollNotificationObserver(
          child: MarkdownHistoryScope(
            retained: _retainedReplies,
            child: isDesktop ? SelectionArea(child: history) : history,
          ),
        ),
      ),
    );
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) {
        if (event.depth != 0) return false;
        if (key != null && (!widget.reachesNewest || _savedWhileFilling)) {
          _savePosition(rows, key, event.metrics.extentBefore);
        }
        _updateNewestEnd();
        return false;
      },
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          if (widget.hugsMessages)
            list
          else
            Positioned.fill(
              child: SidebarReflow(
                sidebarOpen: sidebarOpen,
                width: width,
                child: list,
              ),
            ),
          Positioned(
            bottom: 10,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.isLoadingNewerHistory)
                  const IgnorePointer(
                    child: _HistoryLoadingIndicator(
                      key: ValueKey<String>('loading-newer-history'),
                    ),
                  ),
                ValueListenableBuilder(
                  valueListenable: _showJumpButton,
                  builder: (context, visible, child) =>
                      visible ? child! : const SizedBox.shrink(),
                  child: _JumpToBottomButton(
                    controller: _scrollController,
                    onJumpToNewest: jumpToNewest == null
                        ? null
                        : () => _jumpToNewest(jumpToNewest),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBottomPanel(double maxHeight) {
    final prompt = widget.activePrompt ?? _interruptedPrompt;
    final onRespond = widget.onRespondToPrompt;
    final showPrompt = widget.activePrompt != null && onRespond != null;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!widget.hugsMessages)
            Visibility(
              visible: !showPrompt,
              maintainState: true,
              child: _buildComposer(maxHeight),
            ),
          if (prompt != null && onRespond != null)
            Flexible(
              child: Visibility(
                visible: showPrompt,
                maintainState: true,
                child: PromptPanel(
                  prompt: prompt,
                  laterCount: widget.laterPromptCount,
                  connectionSnapshot: widget.connectionSnapshot,
                  isSubmitting:
                      widget.isRespondingToPrompt || _promptPauseTimer != null,
                  errorText: widget.promptError,
                  onRespond: (response) => onRespond(prompt.promptId, response),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildComposer(double maxHeight) {
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: ChatComposer(
        connectionSnapshot: widget.connectionSnapshot,
        placeholder: widget.inboxCard == null
            ? 'Ask a follow-up'
            : 'Write a reply',
        slashCommands: widget.slashCommands,
        onSubmit: _handleSubmitMessage,
        isWorking: widget.isWorking,
        isStopping: widget.isStopping,
        onStop: widget.onStopTurn,
        errorText: widget.composerError,
        pendingMessages: widget.pendingMessages,
        onTakeQueuedMessage: widget.onTakeQueuedMessage,
      ),
    );
  }
}

class _HistoryScrollController extends ScrollController {
  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => _HistoryScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
  );

  /// Animations aim at a fixed offset, so one that outlives a change below the
  /// reader would carry them away from what they are reading.
  void stopAnimating() {
    if (hasClients) (position as _HistoryScrollPosition).stopAnimating();
  }
}

class _HistoryScrollPosition extends ScrollPositionWithSingleContext {
  new({required super.physics, required super.context, super.oldPosition})
    : super(keepScrollOffset: false);

  void stopAnimating() {
    if (activity is DrivenScrollActivity) goIdle();
  }
}

class _JumpToBottomButton extends StatelessWidget {
  const new({required this.controller, required this.onJumpToNewest});

  final ScrollController controller;
  final VoidCallback? onJumpToNewest;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Material(
      elevation: 3,
      color: colors.raise,
      shape: CircleBorder(side: BorderSide(color: colors.line2)),
      child: ApolloRoundIconButton(
        tooltip: 'Jump to bottom',
        transparent: true,
        onPressed: () async {
          if (onJumpToNewest case final jumpToNewest?) return jumpToNewest();
          final bottom = controller.position.minScrollExtent;
          if (MediaQuery.disableAnimationsOf(context)) {
            controller.jumpTo(bottom);
            return;
          }
          await controller.animateTo(
            bottom,
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          );
        },
        icon: const Icon(Icons.arrow_downward_rounded),
      ),
    );
  }
}

class _SelectableRow extends StatefulWidget {
  const new({required this.child, super.key});

  final Widget child;

  @override
  State<_SelectableRow> createState() => _SelectableRowState();
}

class _SelectableRowState extends State<_SelectableRow> {
  final _selection = _MessageSelection();

  @override
  void dispose() {
    _selection.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      SelectionContainer(delegate: _selection, child: widget.child);
}

class _MessageSelection extends StaticSelectionContainerDelegate {
  bool _startPastMessage = false;
  bool _endPastMessage = false;

  @override
  SelectionResult dispatchSelectionEvent(SelectionEvent event) {
    if (event is SelectionEdgeUpdateEvent) {
      final bottom = MatrixUtils.transformPoint(
        getTransformTo(null),
        containerSize.bottomLeft(Offset.zero),
      );
      final below = event.globalPosition.dy > bottom.dy;
      if (event.type == SelectionEventType.startEdgeUpdate) {
        _startPastMessage = below;
      } else {
        _endPastMessage = below;
      }
    } else {
      _startPastMessage = false;
      _endPastMessage = event is SelectAllSelectionEvent;
    }
    return super.dispatchSelectionEvent(event);
  }

  @override
  SelectedContent? getSelectedContent() {
    final text = StringBuffer();
    Rect? previous;
    for (final block in selectables) {
      final part = block.getSelectedContent()?.plainText;
      if (part == null || part.isEmpty) continue;
      final bounds = MatrixUtils.transformRect(
        getTransformFrom(block),
        block.boundingBoxes.first,
      );
      if (previous != null) {
        text.write(bounds.top >= previous.bottom ? '\n' : ' ');
      }
      text.write(part);
      previous = bounds;
    }
    if (text.isEmpty) return null;
    if (isDesktop && (_startPastMessage || _endPastMessage)) text.writeln();
    return SelectedContent(plainText: text.toString());
  }
}

final class _HistoryKey extends ValueKey<(String, bool)> {
  const new(super.value);
}

/// The offset is from the top of the message, or from its bottom with
/// `fromStart`. With `inReply`, it is from the top of the reply after it.
typedef _Bookmark = ({
  _MessageKey? message,
  double offset,
  bool fromStart,
  bool inReply,
});

typedef _ReadingPosition = ({
  RenderBox message,
  double start,
  double end,
  double height,
  double hidden,
  double width,
});

typedef _NewerRows = ({
  int count,
  RenderBox firstOld,
  double firstOldStart,
  RenderBox lastOld,
  double spaceBelow,
});

class _TopAlignedSliver extends SingleChildRenderObjectWidget {
  const new({required this.fillsViewport, required Widget sliver, super.key})
    : super(child: sliver);

  final bool fillsViewport;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderTopAlignedSliver(fillsViewport: fillsViewport);
}

class _RenderTopAlignedSliver extends RenderProxySliver {
  new({required this.fillsViewport});

  final bool fillsViewport;
  double _activityDelta = 0;

  void adjustForActivity(double heightChange) {
    _activityDelta += heightChange;
    markNeedsLayout();
  }

  @override
  void performLayout() {
    if (_activityDelta != 0) {
      final correction = math.max(
        -constraints.scrollOffset,
        _activityDelta - geometry!.paintOrigin,
      );
      _activityDelta = 0;
      if (correction != 0) {
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
        return;
      }
    }
    child!.layout(constraints, parentUsesSize: true);
    final childGeometry = child!.geometry!;
    if (childGeometry.scrollOffsetCorrection != null) {
      geometry = childGeometry;
      return;
    }
    final slack =
        constraints.viewportMainAxisExtent - childGeometry.scrollExtent;
    if (!fillsViewport || slack <= 0) {
      geometry = childGeometry;
      return;
    }
    final shift = math.min(
      slack,
      math.max<double>(
        0,
        constraints.remainingPaintExtent - childGeometry.paintExtent,
      ),
    );

    geometry = SliverGeometry(
      scrollExtent: childGeometry.scrollExtent,
      paintOrigin: childGeometry.paintOrigin + shift,
      paintExtent: childGeometry.paintExtent,
      layoutExtent: childGeometry.layoutExtent,
      maxPaintExtent: childGeometry.maxPaintExtent,
      maxScrollObstructionExtent: childGeometry.maxScrollObstructionExtent,
      hitTestExtent: childGeometry.hitTestExtent,
      visible: childGeometry.visible,
      hasVisualOverflow: childGeometry.hasVisualOverflow,
      cacheExtent: childGeometry.cacheExtent,
    );
  }
}

class _HistoryList extends SliverList {
  const new({
    required super.delegate,
    required this.rows,
    required this.reveal,
    required this.reachesNewest,
    required this.spaceBelow,
    required this.isStreaming,
    super.key,
  });

  final _ConversationRows rows;
  final int? reveal;
  final bool reachesNewest;
  final ValueGetter<double> spaceBelow;
  final bool isStreaming;

  _MessageKey? get _windowEnd => reachesNewest ? null : rows.newestMessage;

  @override
  RenderSliverList createRenderObject(BuildContext context) {
    final list = _HistorySliver(
      childManager: context as SliverMultiBoxAdaptorElement,
      isStreaming: isStreaming,
    )..windowEnd = _windowEnd;
    if (reveal != null) return list..reveal = reveal;
    if (key == null) return list;
    final saved = PageStorage.maybeOf(context)
        ?.readState(context, identifier: key);
    if (saved is! _Bookmark) return list;
    final message = saved.message;
    final index = message == null ? null : rows.findIndex(message);
    if (saved.inReply && message == rows.newestMessage && isStreaming) {
      list.restore = (index: 0, offset: saved.offset, fromStart: false);
    } else if (message == null || index != null) {
      list.restore = (
        index: index,
        offset: saved.offset,
        fromStart: saved.fromStart,
      );
    }
    return list;
  }

  @override
  void updateRenderObject(BuildContext context, _HistorySliver renderObject) {
    if (renderObject.windowEnd case final end?) {
      final added = rows.findIndex(end);
      if (added == null) {
        renderObject.lostWindowEnd = true;
      } else if (added > 0) {
        renderObject.holdAbove(added, spaceBelow());
      }
    }
    renderObject
      ..windowEnd = _windowEnd
      ..isStreaming = isStreaming;
  }
}

class _HistorySliver extends RenderSliverList implements ProgressiveViewport {
  new({required super.childManager, required this.isStreaming});

  bool isStreaming;

  static const _revealMargin = 24.0;

  _ReadingPosition? _reading;
  _NewerRows? _newerRows;
  final _filling = <RenderProgressiveColumn>{};
  ({RenderBox row, double extent})? _measured;
  bool _rewraps = false;
  bool _resumeScheduled = false;

  _MessageKey? windowEnd;
  bool lostWindowEnd = false;
  ({int? index, double offset, bool fromStart})? restore;
  int? reveal;

  @override
  SliverConstraints get constraints => reveal == null
      ? super.constraints
      : super.constraints.copyWith(remainingCacheExtent: double.infinity);

  bool _measuresWholeRows = false;

  bool get isFilling => _filling.any((column) => column.attached);

  bool _isFilling(RenderBox row) =>
      _filling.any((column) => column.attached && _rowOf(column) == row);

  double _end(RenderBox child) => childScrollOffset(child)! + child.size.height;

  bool _isInList(RenderBox? row) =>
      row?.parent == this &&
      !(row!.parentData! as SliverMultiBoxAdaptorParentData).keptAlive;

  RenderBox _rowOf(RenderObject descendant) {
    var row = descendant;
    while (row.parent != this) {
      row = row.parent!;
    }
    return row as RenderBox;
  }

  // SliverList measures each row before it lays out the next one, and a row's
  // descendants aren't allowed to read the size of another row.
  @override
  double paintExtentOf(RenderBox child) {
    final extent = super.paintExtentOf(child);
    _measured = (row: child, extent: extent);
    return extent;
  }

  @override
  double extentNeeded(RenderProgressiveColumn column) {
    if (_rewraps) return 0;
    if (restore != null) return double.infinity;
    final row = _rowOf(column);
    final newer = childBefore(row);
    // The rows above are already in place, so a row that comes in below them
    // has to get its final height at once.
    final isBelowPlacedRow = newer != null && newer != _measured?.row;
    if (_measuresWholeRows || isBelowPlacedRow) return double.infinity;
    final start = childScrollOffset(newer ?? row);
    if (start == null) return double.infinity;
    final newerExtent = newer == null ? 0 : _measured!.extent;
    return constraints.scrollOffset +
        constraints.cacheOrigin +
        constraints.remainingCacheExtent -
        start -
        newerExtent;
  }

  @override
  void columnGrew(RenderProgressiveColumn column, double extent) {
    final row = _rowOf(column);
    if (_reading?.message != row) return;
    _shiftReadingPosition(extent, grownRow: row);
  }

  @override
  void resumeLater(RenderProgressiveColumn column) {
    _filling.add(column);
    if (_resumeScheduled) return;
    _resumeScheduled = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _resumeScheduled = false;
      for (final column in _filling) {
        if (column.attached) column.resume();
      }
    });
  }

  void _refill() {
    if (_filling.isEmpty) return;
    final columns = _filling.toList();
    _filling.clear();
    invokeLayoutCallback<SliverConstraints>((_) {
      for (final column in columns) {
        if (column.attached) column.markNeedsLayout();
      }
    });
  }

  RenderBox? get _firstVisible {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (_end(child) > constraints.scrollOffset) return child;
    }
    return null;
  }

  _Bookmark bookmark(_ConversationRows rows, double pixels) {
    final child = _firstVisible;
    if (child != null) {
      final row = rows[rows.length - 1 - indexOf(child)];
      if (row is _TimelineEntryRow) {
        // The top of a row that is still being filled moves.
        final fromStart = _isFilling(child);
        final edge = fromStart ? childScrollOffset(child)! : _end(child);
        return (
          message: _MessageKey(row.entry.stableKey, row.fromEnd),
          offset: pixels - edge,
          fromStart: fromStart,
          inReply: false,
        );
      }
      if (row is _StreamingTailRow) {
        return (
          message: rows.newestMessage,
          offset: pixels - _end(child),
          fromStart: true,
          inReply: true,
        );
      }
    }
    return (message: null, offset: pixels, fromStart: false, inReply: false);
  }

  void keepReadingPosition() {
    final message = _firstVisible;
    if (message == null) {
      _reading = null;
      return;
    }
    final end = _end(message);
    final viewportTop =
        constraints.scrollOffset + constraints.remainingPaintExtent;
    _reading = (
      message: message,
      start: childScrollOffset(message)!,
      end: end,
      height: message.size.height,
      hidden: math.max(0, end - viewportTop),
      width: constraints.crossAxisExtent,
    );
  }

  void _shiftReadingPosition(double delta, {RenderBox? grownRow}) {
    final reading = _reading;
    if (reading == null) return;
    final startDelta = reading.message == grownRow ? 0 : delta;
    _reading = (
      message: reading.message,
      start: reading.start + startDelta,
      end: reading.end + delta,
      height: reading.height,
      hidden: reading.hidden,
      width: reading.width,
    );
  }

  void holdAbove(int newerRows, double spaceBelow) {
    final firstOld = firstChild;
    if (firstOld == null) return;
    keepReadingPosition();
    _newerRows = (
      count: newerRows,
      firstOld: firstOld,
      firstOldStart: childScrollOffset(firstOld)!,
      lastOld: lastChild!,
      spaceBelow: spaceBelow,
    );
  }

  /// Puts the message being read back in place after its index changed. The
  /// framework gives each moved row the offset of the row it replaces, and
  /// builds new rows at the indexes that the moved ones left.
  double _movedRowsCorrection() {
    final reading = _reading;
    if (reading == null ||
        !_isInList(reading.message) ||
        reading.width != constraints.crossAxisExtent) {
      return 0;
    }
    final message = reading.message;
    if (childScrollOffset(message) == reading.start) return 0;

    var first = message;
    for (
      var newer = childBefore(first);
      newer != null && indexOf(newer) + 1 == indexOf(first);
      newer = childBefore(first)
    ) {
      first = newer;
    }
    final reachesNewest = indexOf(first) == 0;
    if (!reachesNewest) first = message;
    while (firstChild != first) {
      collectGarbage(1, 0);
    }

    final childConstraints = constraints.asBoxConstraints();
    var start = reachesNewest ? 0.0 : reading.start;
    _measuresWholeRows = true;
    for (var row = first; row != message; row = childAfter(row)!) {
      row.layout(childConstraints, parentUsesSize: true);
      _setScrollOffset(row, start);
      start += row.size.height;
    }
    _measuresWholeRows = false;
    _setScrollOffset(message, start);
    final moved = start - reading.start;
    _shiftReadingPosition(moved);
    return moved;
  }

  void _setScrollOffset(RenderBox row, double offset) =>
      (row.parentData! as SliverMultiBoxAdaptorParentData).layoutOffset =
          offset;

  double _replacedWindowCorrection() {
    if (!lostWindowEnd) return 0;
    lostWindowEnd = false;
    if (_isInList(_reading?.message)) return 0;
    _reading = null;
    collectGarbage(childCount, 0);
    return -_pixels;
  }

  double _newerRowsCorrection() {
    final newer = _newerRows;
    _newerRows = null;
    if (newer == null || !_isInList(newer.firstOld)) return 0;
    while (firstChild != newer.firstOld) {
      collectGarbage(1, 0);
    }
    if (_isInList(newer.lastOld)) {
      while (lastChild != newer.lastOld) {
        collectGarbage(0, 1);
      }
    }

    // SliverList would discard every row the reader has on screen and guess
    // where they went. Measure only the new rows, then move the old ones up.
    final childConstraints = constraints.asBoxConstraints();
    invokeLayoutCallback<SliverConstraints>(
      (_) => childManager.createChild(0, after: null),
    );
    var row = firstChild!..layout(childConstraints, parentUsesSize: true);
    var added = row.size.height;
    for (var index = 1; index < newer.count; index++) {
      row = insertAndLayoutChild(
        childConstraints,
        after: row,
        parentUsesSize: true,
      )!;
      added += row.size.height;
    }

    var start = 0.0;
    if (indexOf(newer.firstOld) > newer.count) {
      collectGarbage(newer.count, 0);
      start = newer.firstOldStart + added;
    }
    for (var child = firstChild; child != null; child = childAfter(child)) {
      _setScrollOffset(child, start);
      start += child.size.height;
    }
    if (_reading?.width == constraints.crossAxisExtent) {
      _reading = null;
    } else {
      _shiftReadingPosition(added);
    }
    return math.max(0, added - newer.spaceBelow);
  }

  double get _pixels => constraints.scrollOffset == 0
      ? 0
      : constraints.scrollOffset + constraints.precedingScrollExtent;

  double _restoreCorrection(
    int? index,
    double offset, {
    required bool fromStart,
  }) {
    final last = lastChild;
    final scrolled = constraints.scrollOffset;
    if (index != null &&
        last != null &&
        indexOf(last) < index &&
        _end(last) > scrolled) {
      return _end(last) - scrolled;
    }
    restore = null;
    if (index == null) return offset;
    final pixels = _pixels;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      if (indexOf(child) == index) {
        final edge = fromStart ? childScrollOffset(child)! : _end(child);
        return math.max(0, edge + offset) - pixels;
      }
    }
    return 0;
  }

  void _reveal(int index) {
    var child = lastChild;
    while (child != null && indexOf(child) > index) {
      child = childBefore(child);
    }
    reveal = null;
    if (child == null) return;
    final top = math.min(_end(child) + _revealMargin, geometry!.scrollExtent);
    final pixels =
        constraints.precedingScrollExtent +
        top -
        constraints.viewportMainAxisExtent;
    if (pixels > 0) geometry = SliverGeometry(scrollOffsetCorrection: pixels);
  }

  double _replyCorrection() {
    if (!isStreaming || restore != null || windowEnd != null) return 0;
    final reply = firstChild;
    if (reply == null || indexOf(reply) != 0 || !reply.hasSize) return 0;
    // The scroll controller has no usable position while a list is being opened
    // or replaced, so ask the viewport.
    final viewport = RenderAbstractViewport.of(this) as RenderViewportBase;
    final pixels = viewport.offset.pixels;
    if (pixels <= 0) return 0;

    // A large chunk can evict the visible history before SliverList finishes
    // layout. Measure the reply first so the cache follows the reader.
    final height = reply.size.height;
    reply.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    final delta = reply.size.height - height;
    _shiftReadingPosition(delta, grownRow: reply);
    return math.max(-pixels, delta);
  }

  double _rewrapCorrection() {
    final reading = _reading;
    if (restore != null ||
        reading == null ||
        !_isInList(reading.message) ||
        reading.width == constraints.crossAxisExtent) {
      return 0;
    }
    _reading = null;

    // SliverList can discard the message being read while it lays out the new
    // width. Measure up to that message first so the cache follows the reader.
    final childConstraints = constraints.asBoxConstraints();
    var end = childScrollOffset(firstChild!)!;
    _rewraps = true;
    for (var child = firstChild; child != null; child = childAfter(child)) {
      child.layout(childConstraints, parentUsesSize: true);
      end += child.size.height;
      if (child == reading.message) break;
    }
    _rewraps = false;
    final growth = reading.message.size.height / reading.height;
    final moved = end - reading.end - reading.hidden * (growth - 1);
    return math.max(-_pixels, moved);
  }

  @override
  void performLayout() {
    _refill();
    final windowCorrection =
        _replacedWindowCorrection() + _newerRowsCorrection();
    if (windowCorrection != 0) {
      geometry = SliverGeometry(scrollOffsetCorrection: windowCorrection);
      return;
    }
    final movedRowsCorrection = _movedRowsCorrection();
    if (movedRowsCorrection != 0) {
      geometry = SliverGeometry(scrollOffsetCorrection: movedRowsCorrection);
      return;
    }
    final rewrapCorrection = _rewrapCorrection();
    if (rewrapCorrection != 0) {
      geometry = SliverGeometry(scrollOffsetCorrection: rewrapCorrection);
      return;
    }
    final replyCorrection = _replyCorrection();
    if (replyCorrection != 0) {
      geometry = SliverGeometry(scrollOffsetCorrection: replyCorrection);
      return;
    }
    super.performLayout();
    if (reveal case final index?) {
      _reveal(index);
      return;
    }
    if (restore case (:final index, :final offset, :final fromStart)) {
      final correction = _restoreCorrection(
        index,
        offset,
        fromStart: fromStart,
      );
      if (correction != 0) {
        geometry = SliverGeometry(scrollOffsetCorrection: correction);
      }
      return;
    }
    final reading = _reading;
    _reading = null;
    if (reading == null ||
        !_isInList(reading.message) ||
        geometry?.scrollOffsetCorrection != null) {
      return;
    }
    final moved = _end(reading.message) - reading.end;
    if (moved == 0) return;
    geometry = SliverGeometry(scrollOffsetCorrection: moved);
  }
}

sealed class _ConversationListRow {
  const new();
}

final class _OlderHistoryRow extends _ConversationListRow {
  const new();
}

final class _InboxSeedRow extends _ConversationListRow {
  const new(this.card);

  final InboxCard card;
}

final class _UsageLimitRow extends _ConversationListRow {
  const new();
}

const _liveActivityKey = ValueKey<String>('live-activity-tail');
const _inboxSeedKey = ValueKey<String>('inbox-thread-seed');

final class _MessageKey extends ValueKey<String> {
  const new(super.value, this.fromEnd);

  final int fromEnd;
}

final class _TimelineEntryRow extends _ConversationListRow {
  const new({
    required this.entry,
    required this.fromEnd,
    required this.isFirst,
    required this.showDaySeparator,
  });

  final ChatTimelineEntry entry;
  final int fromEnd;
  final bool isFirst;
  final bool showDaySeparator;
}

final class _StreamingTailRow extends _ConversationListRow {
  const new({required this.streamingText, required this.isFirst});

  final ValueListenable<String> streamingText;
  final bool isFirst;
}

final class _LiveActivityTailRow extends _ConversationListRow {
  const new({required this.steps, required this.isFirst, this.activePrompt});

  final ValueListenable<List<ActivityStep>>? steps;
  final ChatActivePrompt? activePrompt;
  final bool isFirst;
}

final class _FailedTurnTailRow extends _ConversationListRow {
  const new({
    required this.failedTurn,
    required this.showFallbackError,
    required this.isFirst,
  });

  final FailedTurnState failedTurn;
  final bool showFallbackError;
  final bool isFirst;
}

final class _ConversationRows {
  new(this.timeline, this.seed);

  final List<ChatTimelineEntry> timeline;
  final InboxCard? seed;
  final _insertions = <(int, _ConversationListRow)>[];

  int get length => timeline.length + _insertions.length;
  bool get isEmpty => length == 0;

  _MessageKey? get newestMessage {
    final newest = timeline.lastOrNull;
    return newest == null ? null : _MessageKey(newest.stableKey, 0);
  }

  void insert(int index, _ConversationListRow row) =>
      _insertions.add((index, row));
  void add(_ConversationListRow row) => insert(length, row);

  int? findIndex(Key key) {
    if (key == _liveActivityKey) return _insertedIndex<_LiveActivityTailRow>();
    if (key == _inboxSeedKey) return _insertedIndex<_InboxSeedRow>();
    if (key is! _MessageKey) return null;
    var index = timeline.length - 1 - key.fromEnd;
    if (index < 0 || timeline[index].stableKey != key.value) {
      index = timeline.lastIndexWhere((entry) => entry.stableKey == key.value);
      if (index < 0) return null;
    }
    for (final (position, _) in _insertions) {
      if (index >= position) index++;
    }
    return length - 1 - index;
  }

  int? _insertedIndex<T extends _ConversationListRow>() {
    for (final (position, row) in _insertions) {
      if (row is T) return length - 1 - position;
    }
    return null;
  }

  _ConversationListRow operator [](int rowIndex) {
    var index = rowIndex;
    for (var i = _insertions.length - 1; i >= 0; i--) {
      final (position, row) = _insertions[i];
      if (index == position) return row;
      if (index > position) index--;
    }
    final entry = timeline[index];
    final previous = index > 0
        ? timeline[index - 1].createdAt
        : seed?.createdAt;
    return _TimelineEntryRow(
      entry: entry,
      fromEnd: timeline.length - 1 - index,
      isFirst: rowIndex == 0,
      showDaySeparator:
          previous == null || !isSameLocalDay(previous, entry.createdAt),
    );
  }
}

_ConversationRows _buildConversationRows({
  required List<ChatTimelineEntry> timeline,
  required InboxCard? seed,
  required ValueListenable<String>? streamingText,
  required ValueListenable<List<ActivityStep>>? liveActivitySteps,
  required ChatActivePrompt? activePrompt,
  required FailedTurnState? failedTurn,
  required bool isWorking,
  required bool isLoadingOlderHistory,
  required bool reachesNewest,
}) {
  final rows = _ConversationRows(timeline, seed);
  if (isLoadingOlderHistory) {
    rows.insert(0, const _OlderHistoryRow());
  } else if (seed != null) {
    rows.insert(0, _InboxSeedRow(seed));
  }
  if (!reachesNewest) return rows;
  final lastEntry = timeline.lastOrNull;
  final hasAssistantFailureText =
      lastEntry is PersistedMessageEntry &&
      lastEntry.message.role == ChatMessageRole.assistant;
  if (activePrompt?.content case ChatChoicePickerPrompt(isOffer: true)) {
    final index = hasAssistantFailureText ? rows.length - 1 : rows.length;
    rows.insert(index, const _UsageLimitRow());
    return rows;
  }

  final turnBoundPrompt =
      activePrompt != null && activePrompt.kind.isHermesWaiting
      ? activePrompt
      : null;
  final hasActivity = streamingText != null
      ? liveActivitySteps != null
      : isWorking;
  final showActivity = hasActivity || turnBoundPrompt != null;
  if (showActivity) {
    rows.add(
      _LiveActivityTailRow(
        steps: liveActivitySteps,
        activePrompt: turnBoundPrompt,
        isFirst: rows.isEmpty,
      ),
    );
  }
  if (streamingText != null) {
    rows.add(
      _StreamingTailRow(streamingText: streamingText, isFirst: rows.isEmpty),
    );
  } else if (!showActivity && failedTurn != null && activePrompt == null) {
    rows.add(
      _FailedTurnTailRow(
        failedTurn: failedTurn,
        showFallbackError: !hasAssistantFailureText,
        isFirst: rows.isEmpty,
      ),
    );
  }
  return rows;
}

bool _didPrependTimeline(
  List<ChatTimelineEntry> previous,
  List<ChatTimelineEntry> current,
) {
  if (current.length <= previous.length) {
    return false;
  }
  final oldFirstKey = previous.first.stableKey;
  if (current.first.stableKey == oldFirstKey) {
    return false;
  }
  return current.any((entry) => entry.stableKey == oldFirstKey);
}

const _olderHistoryIndicator = _HistoryLoadingIndicator(
  key: ValueKey<String>('loading-older-history'),
);

class _HistoryLoadingIndicator extends StatelessWidget {
  const new({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Center(
        heightFactor: 1,
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: colors.ink3),
        ),
      ),
    );
  }
}

class _TimelineItem extends StatefulWidget {
  const new({
    required this.entry,
    required this.isFirst,
    required this.showDaySeparator,
    this.onRetryOutboxMessage,
    this.loadActivitySteps,
    this.highlight,
    super.key,
  });

  final ChatTimelineEntry entry;
  final bool isFirst;
  final bool showDaySeparator;
  final Animation<double>? highlight;
  final Future<void> Function(String clientMessageId)? onRetryOutboxMessage;
  final LoadActivitySteps? loadActivitySteps;

  @override
  State<_TimelineItem> createState() => _TimelineItemState();
}

class _TimelineItemState extends State<_TimelineItem> {
  _TimelineEntryWidget? _content;

  @override
  Widget build(BuildContext context) {
    final cached = _content;
    if (cached == null ||
        cached.entry != widget.entry ||
        cached.onRetryOutboxMessage != widget.onRetryOutboxMessage ||
        cached.loadActivitySteps != widget.loadActivitySteps) {
      _content = _TimelineEntryWidget(
        entry: widget.entry,
        onRetryOutboxMessage: widget.onRetryOutboxMessage,
        loadActivitySteps: widget.loadActivitySteps,
      );
    }
    return Padding(
      padding: EdgeInsets.only(top: widget.isFirst ? 0 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.showDaySeparator)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: SelectionContainer.disabled(
                child: Text(
                  formatLongCalendarDate(widget.entry.createdAt.toLocal()),
                  textAlign: TextAlign.center,
                  style: ApolloTypography.caption(context.apolloColors),
                ),
              ),
            ),
          if (widget.highlight case final highlight?)
            CustomPaint(
              painter: _FocusHighlightPainter(
                progress: highlight,
                color: context.apolloColors.wash,
              ),
              child: _content,
            )
          else
            _content!,
        ],
      ),
    );
  }
}

class _FocusHighlightPainter extends CustomPainter {
  new({required this.progress, required this.color}) : super(repaint: progress);

  final Animation<double> progress;
  final Color color;

  static const _fade = Interval(0.6, 1, curve: Curves.easeOut);

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = 1 - _fade.transform(progress.value);
    if (opacity == 0) return;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const EdgeInsets.symmetric(
          horizontal: 10,
          vertical: 7,
        ).inflateRect(Offset.zero & size),
        const Radius.circular(14),
      ),
      Paint()..color = color.withValues(alpha: color.a * opacity),
    );
  }

  @override
  bool shouldRepaint(_FocusHighlightPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _TimelineEntryWidget extends StatelessWidget {
  const new({
    required this.entry,
    this.onRetryOutboxMessage,
    this.loadActivitySteps,
  });

  final ChatTimelineEntry entry;
  final Future<void> Function(String clientMessageId)? onRetryOutboxMessage;
  final LoadActivitySteps? loadActivitySteps;

  @override
  Widget build(BuildContext context) {
    return switch (entry) {
      PersistedMessageEntry(:final message) => _PersistedMessageBlock(
        message: message,
        loadActivitySteps: loadActivitySteps,
      ),
      OutboxMessageEntry(:final outboxMessage) => _UserMessage(
        parts: [outboxMessage.text],
        spokenLines: outboxMessage.spokenLines,
        attachments: outboxMessage.attachments.map(AttachmentCard.local),
        outboxStatus: outboxMessage.status,
        onRetry: onRetryOutboxMessage == null
            ? null
            : () => unawaited(
                onRetryOutboxMessage!(outboxMessage.clientMessageId),
              ),
      ),
    };
  }
}

class _PersistedMessageBlock extends StatelessWidget {
  const new({required this.message, this.loadActivitySteps});

  final ChatMessage message;
  final LoadActivitySteps? loadActivitySteps;

  Widget _reply() {
    final body = ApolloMarkdownBody(data: message.content);
    if (isDesktop) return body;
    return SelectionArea(child: _SelectableRow(child: body));
  }

  @override
  Widget build(BuildContext context) {
    final activity = message.stepCount == 0
        ? null
        : SelectionContainer.disabled(
            child: CompletedActivityFold(
              key: PageStorageKey((message.conversationId, message.identity)),
              message: message,
              loadSteps: loadActivitySteps,
            ),
          );
    return switch (message.role) {
      ChatMessageRole.user => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          ?activity,
          _UserMessage(
            parts: message.steeringParts.isEmpty
                ? [message.content]
                : message.steeringParts,
            spokenLines: message.spokenLines,
            attachments: message.attachments.map(AttachmentCard.remote),
          ),
        ],
      ),
      ChatMessageRole.assistant => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          ?activity,
          if (message.content.isNotEmpty) _reply(),
          if (isVoiceMessage(message.content, message.attachments))
            AttachmentCard.remote(message.attachments.single)
                .voicePlayer(context)
          else
            for (final file in message.attachments) AttachmentCard.remote(file),
          if (message.spokenLines.isNotEmpty)
            _MessageLines([
              for (final line in message.spokenLines) _spokenLine(line),
            ]),
        ],
      ),
    };
  }
}

Widget _spokenLine(SpokenLine line) => line.isUser
    ? _UserMessageBubble(
        text: line.text,
        attachments: const [],
        isRequest: line.isRequest,
      )
    : _VoiceLine(line.text);

class _MessageLines extends StatelessWidget {
  const new(this.lines);

  final List<Widget> lines;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: lines,
  );
}

/// Requests in [spokenLines] are shown instead of [parts].
class _UserMessage extends StatelessWidget {
  const new({
    required this.parts,
    required this.spokenLines,
    required this.attachments,
    this.outboxStatus,
    this.onRetry,
  });

  final List<String> parts;
  final List<SpokenLine> spokenLines;
  final Iterable<AttachmentCard> attachments;
  final OutboxMessageStatus? outboxStatus;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final lines = [
      if (!spokenLines.any((line) => line.isRequest))
        for (final part in parts) (isUser: true, isRequest: true, text: part),
      ...spokenLines,
    ];
    final last = lines.lastIndexWhere((line) => line.isRequest);
    return _MessageLines([
      for (final (index, line) in lines.indexed)
        if (index == last)
          _UserMessageBubble(
            text: line.text,
            attachments: attachments,
            outboxStatus: outboxStatus,
            onRetry: onRetry,
          )
        else
          _spokenLine(line),
    ]);
  }
}

/// What the voice said in a Live call. Quieter than an answer from Hermes.
class _VoiceLine extends StatelessWidget {
  const new(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 10,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Icon(
            Icons.graphic_eq_rounded,
            size: 16,
            color: colors.accent,
            semanticLabel: 'Voice',
          ),
        ),
        Expanded(
          child: _MessageText(
            text,
            style: ApolloTypography.message(colors)
                .copyWith(color: colors.ink2),
          ),
        ),
      ],
    );
  }
}

class _MessageText extends StatelessWidget {
  const new(this.text, {required this.style});

  final String text;
  final TextStyle style;

  @override
  Widget build(BuildContext context) =>
      SelectionContainer.maybeOf(context) != null
      ? Text(text, style: style)
      : SelectableText(text, style: style);
}

class _UserMessageBubble extends StatelessWidget {
  const new({
    required this.text,
    required this.attachments,
    this.isRequest = true,
    this.outboxStatus,
    this.onRetry,
  });

  final Iterable<AttachmentCard> attachments;

  final String text;

  /// Whether Hermes gets it, instead of only the voice.
  final bool isRequest;
  final OutboxMessageStatus? outboxStatus;
  final VoidCallback? onRetry;

  static const BorderRadius _bubbleRadius = BorderRadius.only(
    topLeft: Radius.circular(24),
    topRight: Radius.circular(24),
    bottomLeft: Radius.circular(24),
    bottomRight: Radius.circular(8),
  );

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final maxBubbleWidth = math.min<double>(
      296,
      MediaQuery.sizeOf(context).width * 0.78,
    );
    if (isVoiceMessage(text, attachments)) {
      return _withStatus(
        attachments.first.voicePlayer(context),
        maxBubbleWidth,
      );
    }
    final isQueued = outboxStatus == OutboxMessageStatus.pending;
    final isFailed = outboxStatus == OutboxMessageStatus.failed;
    final isOutlined = isQueued || isFailed;
    final textColor = isOutlined || !isRequest ? colors.ink : colors.bubbleInk;

    final textStyle = isSlashCommandText(text)
        ? ApolloTypography.mono(colors)
              .copyWith(fontSize: 14.5, height: 22 / 14.5, color: textColor)
        : ApolloTypography.message(colors).copyWith(color: textColor);

    final message = _MessageText(text, style: textStyle);
    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      child: attachments.isEmpty
          ? message
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [...attachments, if (text.isNotEmpty) message],
            ),
    );

    final Widget bubble;
    if (isQueued) {
      bubble = CustomPaint(
        painter: _DashedRRectBorderPainter(
          color: colors.line2,
          borderRadius: _bubbleRadius,
        ),
        child: body,
      );
    } else {
      bubble = DecoratedBox(
        decoration: BoxDecoration(
          color: switch (isRequest) {
            _ when isFailed => Colors.transparent,
            true => colors.bubble,
            false => colors.sunk,
          },
          borderRadius: _bubbleRadius,
          border: isFailed ? Border.all(color: colors.alert, width: 1.5) : null,
        ),
        child: body,
      );
    }

    return _withStatus(bubble, maxBubbleWidth);
  }

  Widget _withStatus(Widget bubble, double maxBubbleWidth) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
          child: bubble,
        ),
        if (outboxStatus != null) ...[
          const SizedBox(height: 7),
          SelectionContainer.disabled(
            child: _OutboxStatusMeta(status: outboxStatus!, onRetry: onRetry),
          ),
        ],
      ],
    );
  }
}

class _OutboxStatusMeta extends StatelessWidget {
  const new({required this.status, this.onRetry});

  final OutboxMessageStatus status;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    if (status == OutboxMessageStatus.failed) {
      return Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 10,
        runSpacing: 4,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.error_outline_rounded, size: 14, color: colors.alert),
              const SizedBox(width: 6),
              Text(
                'Not sent',
                style: ApolloTypography.caption(colors)
                    .copyWith(color: colors.alert),
              ),
            ],
          ),
          if (onRetry != null)
            ApolloInkWell(
              onTap: onRetry,
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'Try again',
                  style: ApolloTypography.caption(colors)
                      .copyWith(color: colors.ink, fontWeight: FontWeight.w600),
                ),
              ),
            ),
        ],
      );
    }

    final label = status == OutboxMessageStatus.sending
        ? 'Sending...'
        : 'Sends when Hermes is back';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.schedule_rounded, size: 13, color: colors.ink3),
        const SizedBox(width: 6),
        Flexible(child: Text(label, style: ApolloTypography.caption(colors))),
      ],
    );
  }
}

class _FailedTurnRetrySection extends StatelessWidget {
  const new({
    required this.failedTurn,
    required this.showFallbackError,
    this.onRetry,
  });

  final FailedTurnState failedTurn;
  final bool showFallbackError;
  final Future<void> Function()? onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final retryColor = onRetry == null ? colors.ink3 : colors.ink;
    final fallbackMessage =
        failedTurn.error ??
        "Something went wrong and I couldn't finish this reply.";

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showFallbackError) ...[
          SelectableText(
            fallbackMessage,
            style: ApolloTypography.message(colors),
          ),
          const SizedBox(height: 12),
        ],
        Material(
          color: colors.sunk,
          borderRadius: BorderRadius.circular(20),
          child: ApolloInkWell(
            key: const ValueKey<String>('retry-failed-turn-button'),
            onTap: onRetry == null ? null : () => unawaited(onRetry!()),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded, size: 16, color: retryColor),
                  const SizedBox(width: 8),
                  Text(
                    'Try again',
                    style: ApolloTypography.segmentLabel(retryColor),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedRRectBorderPainter extends CustomPainter {
  const new({required this.color, required this.borderRadius});

  static const double _strokeWidth = 1.5;
  static const double _dashLength = 5;
  static const double _gapLength = 4;

  final Color color;
  final BorderRadius borderRadius;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final rrect = borderRadius.toRRect(rect).deflate(_strokeWidth / 2);
    final path = Path()..addRRect(rrect);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = _strokeWidth
      ..strokeCap = StrokeCap.round;

    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + _dashLength, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += _dashLength + _gapLength;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedRRectBorderPainter oldDelegate) {
    return oldDelegate.color != color ||
        oldDelegate.borderRadius != borderRadius;
  }
}

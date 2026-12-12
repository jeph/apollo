import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/activity/activity_step_widgets.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_card_view.dart';
import 'package:material_ui/material_ui.dart';

bool _hasVisibleStreamingText(String? text) {
  return text != null && text.trim().isNotEmpty;
}

class ConversationScreen extends StatefulWidget {
  const new({
    required this.conversation,
    required this.timeline,
    required this.isWorking,
    required this.onOpenMenu,
    required this.onStartNewConversation,
    required this.onSubmitMessage,
    this.inboxCard,
    this.now,
    this.connectionSnapshot = const ChatConnectionSnapshot.connected(),
    this.streamingText,
    this.liveActivitySteps = const [],
    this.slashCommands = const [],
    this.activePrompt,
    this.isRespondingToPrompt = false,
    this.promptError,
    this.failedTurn,
    this.isStopping = false,
    this.isLoadingOlderHistory = false,
    this.canLoadOlderHistory = false,
    this.onLoadOlderHistory,
    this.onStopTurn,
    this.onRespondToPrompt,
    this.onRetryOutboxMessage,
    this.onRetryFailedTurn,
    this.composerError,
    this.onTapLink,
    this.compact = false,
    super.key,
  });

  factory fromController({
    required ChatController controller,
    required VoidCallback? onOpenMenu,
    bool compact = false,
  }) {
    final card = controller.activeInboxCard;
    return ConversationScreen(
      key: ValueKey<Object?>(controller.activeConversationId ?? card?.cardId),
      compact: compact,
      inboxCard: card,
      now: controller.now(),
      conversation: controller.activeConversation,
      timeline: controller.activeTimeline,
      connectionSnapshot: controller.connectionSnapshot,
      streamingText: controller.activeStreamingText,
      liveActivitySteps: controller.activeLiveActivitySteps,
      slashCommands: controller.slashCommands,
      activePrompt: controller.activePrompt,
      isRespondingToPrompt: controller.isActivePromptResponding,
      promptError: controller.promptError,
      failedTurn: controller.activeFailedTurn,
      isWorking: controller.isActiveConversationWorking,
      isStopping: controller.isActiveConversationStopping,
      isLoadingOlderHistory: controller.isLoadingOlderHistory,
      canLoadOlderHistory: controller.canLoadOlderHistory,
      onLoadOlderHistory: controller.loadOlderHistory,
      onOpenMenu: onOpenMenu,
      onStartNewConversation: controller.startNewConversation,
      onSubmitMessage: controller.submitMessage,
      onStopTurn: () async {
        await controller.stopActiveTurn();
      },
      onRespondToPrompt: controller.respondToActivePrompt,
      onRetryOutboxMessage: controller.retryOutboxMessage,
      onRetryFailedTurn: controller.retryActiveFailedTurn,
      composerError: controller.composerError,
    );
  }

  final bool compact;
  final Conversation? conversation;
  final InboxCard? inboxCard;
  final DateTime? now;
  final List<ChatTimelineEntry> timeline;
  final ChatConnectionSnapshot connectionSnapshot;
  final String? streamingText;
  final List<ActivityStep> liveActivitySteps;
  final List<SlashCommand> slashCommands;
  final ChatActivePrompt? activePrompt;
  final bool isRespondingToPrompt;
  final String? promptError;
  final FailedTurnState? failedTurn;
  final bool isWorking;
  final bool isStopping;
  final bool isLoadingOlderHistory;
  final bool canLoadOlderHistory;
  final Future<void> Function()? onLoadOlderHistory;
  final VoidCallback? onOpenMenu;
  final VoidCallback onStartNewConversation;
  final Future<bool> Function(String text) onSubmitMessage;
  final Future<void> Function()? onStopTurn;
  final ChatPromptResponseHandler? onRespondToPrompt;
  final Future<void> Function(String clientMessageId)? onRetryOutboxMessage;
  final Future<void> Function()? onRetryFailedTurn;
  final String? composerError;
  final ApolloMarkdownLinkHandler? onTapLink;

  @override
  State<ConversationScreen> createState() => _ConversationScreenState();
}

class _ConversationScreenState extends State<ConversationScreen> {
  static const double _autoScrollThreshold = 180;
  static const double _loadOlderThreshold = 120;

  final ScrollController _scrollController = ScrollController();
  bool _scrollScheduled = false;
  bool _didInitialScrollToBottom = false;
  bool _olderLoadInFlight = false;
  Size? _timelineSize;

  bool get _inOverlay => widget.onOpenMenu == null;

  @override
  void initState() {
    super.initState();
    if (widget.timeline.isNotEmpty ||
        _hasVisibleStreamingText(widget.streamingText)) {
      _scheduleScrollToBottom();
    } else {
      _didInitialScrollToBottom = true;
    }
  }

  @override
  void didUpdateWidget(covariant ConversationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedConversation =
        widget.conversation?.id != oldWidget.conversation?.id;
    if (switchedConversation) {
      _didInitialScrollToBottom = false;
      _olderLoadInFlight = false;
      _scheduleScrollToBottom();
      return;
    }

    final initialPopulate =
        oldWidget.timeline.isEmpty && widget.timeline.isNotEmpty;
    if (initialPopulate) {
      _scheduleScrollToBottom();
      return;
    }

    if (_didPrependTimeline(oldWidget.timeline, widget.timeline)) {
      if (!_inOverlay) _preserveScrollPositionAfterPrepend();
      return;
    }

    final grew =
        widget.timeline.length > oldWidget.timeline.length ||
        widget.liveActivitySteps.length > oldWidget.liveActivitySteps.length ||
        widget.activePrompt?.promptId != oldWidget.activePrompt?.promptId ||
        (widget.isWorking && !oldWidget.isWorking) ||
        (widget.failedTurn != null && oldWidget.failedTurn == null) ||
        (widget.connectionSnapshot.isUnreachable &&
            !oldWidget.connectionSnapshot.isUnreachable);
    final streamingGrew =
        widget.streamingText != oldWidget.streamingText &&
        _hasVisibleStreamingText(widget.streamingText);
    if ((grew || streamingGrew) && _isNearBottom()) {
      _scheduleScrollToBottom();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) {
      return true;
    }
    final position = _scrollController.position;
    final distance = _inOverlay ? position.extentBefore : position.extentAfter;
    return distance < _autoScrollThreshold;
  }

  void _scheduleScrollToBottom() {
    if (_scrollScheduled) {
      return;
    }
    _scrollScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollScheduled = false;
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      _scrollController.jumpTo(
        _inOverlay ? position.minScrollExtent : position.maxScrollExtent,
      );
      _didInitialScrollToBottom = true;
    });
  }

  void _preserveScrollPositionAfterPrepend() {
    if (!_scrollController.hasClients) {
      return;
    }
    final previousPixels = _scrollController.position.pixels;
    final previousMaxExtent = _scrollController.position.maxScrollExtent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) {
        return;
      }
      final position = _scrollController.position;
      final extentDelta = position.maxScrollExtent - previousMaxExtent;
      if (extentDelta <= 0) {
        return;
      }
      final target = (previousPixels + extentDelta).clamp(
        position.minScrollExtent,
        position.maxScrollExtent,
      );
      _scrollController.jumpTo(target);
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (!_didInitialScrollToBottom ||
        _olderLoadInFlight ||
        widget.isLoadingOlderHistory ||
        !widget.canLoadOlderHistory ||
        widget.onLoadOlderHistory == null) {
      return false;
    }
    final delta = switch (notification) {
      ScrollUpdateNotification(:final scrollDelta) => scrollDelta ?? 0.0,
      OverscrollNotification(:final overscroll) => overscroll,
      _ => 0.0,
    };
    final metrics = notification.metrics;
    final movingUp = _inOverlay ? delta > 0 : delta < 0;
    final fromTop = _inOverlay ? metrics.extentAfter : metrics.extentBefore;
    if (!movingUp || fromTop > _loadOlderThreshold) {
      return false;
    }
    _triggerLoadOlderHistory();
    return false;
  }

  void _triggerLoadOlderHistory() {
    final callback = widget.onLoadOlderHistory;
    if (callback == null || _olderLoadInFlight) {
      return;
    }
    _olderLoadInFlight = true;
    unawaited(
      callback().whenComplete(() {
        _olderLoadInFlight = false;
      }),
    );
  }

  Future<bool> _handleSubmitMessage(String text) async {
    final accepted = await widget.onSubmitMessage(text);
    if (accepted && mounted) {
      _scheduleScrollToBottom();
    }
    return accepted;
  }

  Widget _buildRow(_ConversationListRow row) {
    return switch (row) {
      _OlderHistoryRow() => const _OlderHistoryLoadingIndicator(),
      _InboxSeedRow(:final card) => Column(
        key: const ValueKey<String>('inbox-thread-seed'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InboxDayHeader(createdAt: card.createdAt, now: widget.now),
          InboxCardView(card: card, onTapLink: widget.onTapLink),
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
      _TimelineEntryRow(
        :final entry,
        :final isFirst,
        :final showDaySeparator,
      ) =>
        _TimelineItem(
          key: ValueKey<String>(entry.stableKey),
          entry: entry,
          isFirst: isFirst,
          showDaySeparator: showDaySeparator,
          onRetryOutboxMessage: widget.onRetryOutboxMessage,
          onTapLink: widget.onTapLink,
        ),
      _ConnectionStatusRow(:final label, :final isFirst) => Padding(
        key: const ValueKey<String>('connection-status-line'),
        padding: EdgeInsets.only(top: isFirst ? 0 : 16),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: ApolloTypography.caption(context.apolloColors),
        ),
      ),
      _LiveActivityTailRow(:final steps, :final activePrompt, :final isFirst) =>
        Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 12),
          child: LiveActivityLine(steps: steps, activePrompt: activePrompt),
        ),
      _StreamingTailRow(:final streamingText, :final isFirst) => Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : 12),
        child: ApolloMarkdownBody(
          key: const ValueKey<String>('streaming-reply'),
          data: streamingText,
          selectable: false,
          onTapLink: widget.onTapLink,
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
            onRetry: widget.onRetryFailedTurn,
          ),
        ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final name = widget.conversation?.title?.trim() ?? '';
    final card = widget.inboxCard;
    final title = card != null && name.isEmpty
        ? card.displayTitle
        : resolveConversationDisplayTitle(widget.conversation);
    final rows = _buildConversationRows(
      timeline: widget.timeline,
      seed: widget.canLoadOlderHistory || widget.isLoadingOlderHistory
          ? null
          : widget.inboxCard,
      connectionSnapshot: widget.connectionSnapshot,
      streamingText: widget.streamingText,
      liveActivitySteps: widget.liveActivitySteps,
      activePrompt: widget.activePrompt,
      failedTurn: widget.failedTurn,
      isWorking: widget.isWorking,
      isLoadingOlderHistory: widget.isLoadingOlderHistory,
    );

    final onOpenMenu = widget.onOpenMenu;
    if (onOpenMenu == null) {
      return Column(
        mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
        children: [
          if (!widget.compact)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
              child: Text(
                title,
                style: ApolloTypography.barTitle(context.apolloColors),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          Flexible(
            fit: widget.compact ? FlexFit.loose : FlexFit.tight,
            child: _buildThread(rows),
          ),
        ],
      );
    }

    final media = MediaQuery.of(context);
    final compactInput =
        media.viewInsets.bottom > 0 &&
        media.size.height - media.viewInsets.bottom < 360;
    return Scaffold(
      body: Column(
        children: [
          if (compactInput)
            SizedBox(height: media.padding.top)
          else
            ChatTopBar(
              onOpenMenu: onOpenMenu,
              title: title,
              subtitle: formatConnectionBannerSubtitle(
                widget.connectionSnapshot,
              ),
              showOfflineIndicator: widget.connectionSnapshot.isUnreachable,
              trailing: ApolloRoundIconButton(
                tooltip: 'New conversation',
                onPressed: widget.onStartNewConversation,
                icon: const Icon(Icons.add_comment_outlined),
              ),
            ),
          Expanded(child: _buildThread(rows, compactInput: compactInput)),
        ],
      ),
    );
  }

  Widget _buildThread(
    List<_ConversationListRow> rows, {
    bool compactInput = false,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableHeight = constraints.maxHeight;
        final maxPanelHeight = compactInput
            ? availableHeight
            : math.min<double>(
                availableHeight - math.min(48.0, availableHeight * 0.25),
                math.max<double>(availableHeight * 0.72, 380),
              );
        return Column(
          mainAxisSize: widget.compact ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Flexible(
              fit: widget.compact ? FlexFit.loose : FlexFit.tight,
              child: LayoutBuilder(
                builder: (context, constraints) =>
                    _buildTimeline(rows, constraints.biggest),
              ),
            ),
            _buildBottomPanel(maxPanelHeight),
          ],
        );
      },
    );
  }

  Widget _buildTimeline(List<_ConversationListRow> rows, Size size) {
    if (!_inOverlay && _timelineSize != size) {
      _timelineSize = size;
      if (_scrollController.hasClients &&
          _scrollController.position.extentAfter == 0) {
        _scheduleScrollToBottom();
      }
    }
    return NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: ListView.builder(
        controller: _scrollController,
        reverse: _inOverlay,
        shrinkWrap: _inOverlay,
        padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
        itemCount: rows.length,
        itemBuilder: (context, index) =>
            _buildRow(rows[_inOverlay ? rows.length - 1 - index : index]),
      ),
    );
  }

  Widget _buildBottomPanel(double maxHeight) {
    final activePrompt = widget.activePrompt;
    final onRespondToPrompt = widget.onRespondToPrompt;
    if (activePrompt != null && onRespondToPrompt != null) {
      return PromptPanel(
        prompt: activePrompt,
        isSubmitting: widget.isRespondingToPrompt,
        errorText: widget.promptError,
        maxHeight: maxHeight,
        onRespond: onRespondToPrompt,
      );
    }
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: ChatComposer(
        placeholder: widget.inboxCard == null
            ? 'Ask a follow-up'
            : 'Reply to Hermes',
        slashCommands: widget.slashCommands,
        onSubmit: _handleSubmitMessage,
        isWorking: widget.isWorking,
        isStopping: widget.isStopping,
        onStop: widget.onStopTurn,
        errorText: widget.composerError,
      ),
    );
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

final class _TimelineEntryRow extends _ConversationListRow {
  const new({
    required this.entry,
    required this.isFirst,
    required this.showDaySeparator,
  });

  final ChatTimelineEntry entry;
  final bool isFirst;
  final bool showDaySeparator;
}

final class _ConnectionStatusRow extends _ConversationListRow {
  const new({required this.label, required this.isFirst});

  final String label;
  final bool isFirst;
}

final class _StreamingTailRow extends _ConversationListRow {
  const new({required this.streamingText, required this.isFirst});

  final String streamingText;
  final bool isFirst;
}

final class _LiveActivityTailRow extends _ConversationListRow {
  const new({required this.steps, required this.isFirst, this.activePrompt});

  final List<ActivityStep> steps;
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

bool _isQueuedOutboxEntry(ChatTimelineEntry entry) {
  return entry is OutboxMessageEntry &&
      entry.outboxMessage.status != OutboxMessageStatus.failed;
}

List<_ConversationListRow> _buildConversationRows({
  required List<ChatTimelineEntry> timeline,
  required InboxCard? seed,
  required ChatConnectionSnapshot connectionSnapshot,
  required String? streamingText,
  required List<ActivityStep> liveActivitySteps,
  required ChatActivePrompt? activePrompt,
  required FailedTurnState? failedTurn,
  required bool isWorking,
  required bool isLoadingOlderHistory,
}) {
  final rows = <_ConversationListRow>[
    if (isLoadingOlderHistory) const _OlderHistoryRow(),
    if (seed != null) _InboxSeedRow(seed),
  ];
  final statusLine = formatConnectionStatusLine(connectionSnapshot);
  var statusInserted = false;

  for (var i = 0; i < timeline.length; i++) {
    final entry = timeline[i];
    if (statusLine != null && !statusInserted && _isQueuedOutboxEntry(entry)) {
      rows.add(_ConnectionStatusRow(label: statusLine, isFirst: rows.isEmpty));
      statusInserted = true;
    }
    final previous = i > 0 ? timeline[i - 1].createdAt : seed?.createdAt;
    rows.add(
      _TimelineEntryRow(
        entry: entry,
        isFirst: rows.isEmpty,
        showDaySeparator:
            previous == null || !isSameLocalDay(previous, entry.createdAt),
      ),
    );
  }

  if (statusLine != null && !statusInserted) {
    rows.add(_ConnectionStatusRow(label: statusLine, isFirst: rows.isEmpty));
  }

  final lastEntry = timeline.lastOrNull;
  final hasAssistantFailureText =
      lastEntry is PersistedMessageEntry &&
      lastEntry.message.role == ChatMessageRole.assistant;
  if (activePrompt?.choicePicker?.isOffer ?? false) {
    final index = hasAssistantFailureText ? rows.length - 1 : rows.length;
    rows.insert(index, const _UsageLimitRow());
    return rows;
  }

  final turnBoundPrompt = activePrompt != null && activePrompt.kind.isTurnBound
      ? activePrompt
      : null;
  final hasStreamingText = _hasVisibleStreamingText(streamingText);
  if (hasStreamingText) {
    if (liveActivitySteps.isNotEmpty || turnBoundPrompt != null) {
      rows.add(
        _LiveActivityTailRow(
          steps: liveActivitySteps,
          activePrompt: turnBoundPrompt,
          isFirst: rows.isEmpty,
        ),
      );
    }
    rows.add(
      _StreamingTailRow(streamingText: streamingText!, isFirst: rows.isEmpty),
    );
    return rows;
  }
  if (isWorking || turnBoundPrompt != null) {
    rows.add(
      _LiveActivityTailRow(
        steps: liveActivitySteps,
        activePrompt: turnBoundPrompt,
        isFirst: rows.isEmpty,
      ),
    );
    return rows;
  }
  if (failedTurn != null && activePrompt == null) {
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
  if (previous.isEmpty || current.length <= previous.length) {
    return false;
  }
  final oldFirstKey = previous.first.stableKey;
  if (current.first.stableKey == oldFirstKey) {
    return false;
  }
  return current.any((entry) => entry.stableKey == oldFirstKey);
}

class _OlderHistoryLoadingIndicator extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      key: const ValueKey<String>('loading-older-history'),
      padding: const EdgeInsets.only(bottom: 14),
      child: Center(
        child: SizedBox(
          width: 18,
          height: 18,
          child: CircularProgressIndicator(strokeWidth: 2, color: colors.ink3),
        ),
      ),
    );
  }
}

class _TimelineItem extends StatelessWidget {
  const new({
    required this.entry,
    required this.isFirst,
    required this.showDaySeparator,
    this.onRetryOutboxMessage,
    this.onTapLink,
    super.key,
  });

  final ChatTimelineEntry entry;
  final bool isFirst;
  final bool showDaySeparator;
  final Future<void> Function(String clientMessageId)? onRetryOutboxMessage;
  final ApolloMarkdownLinkHandler? onTapLink;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: EdgeInsets.only(top: isFirst ? 0 : 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (showDaySeparator)
            Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: Text(
                formatLongCalendarDate(entry.createdAt.toLocal()),
                textAlign: TextAlign.center,
                style: ApolloTypography.caption(colors),
              ),
            ),
          _TimelineEntryWidget(
            entry: entry,
            onRetryOutboxMessage: onRetryOutboxMessage,
            onTapLink: onTapLink,
          ),
        ],
      ),
    );
  }
}

class _TimelineEntryWidget extends StatelessWidget {
  const new({required this.entry, this.onRetryOutboxMessage, this.onTapLink});

  final ChatTimelineEntry entry;
  final Future<void> Function(String clientMessageId)? onRetryOutboxMessage;
  final ApolloMarkdownLinkHandler? onTapLink;

  @override
  Widget build(BuildContext context) {
    return switch (entry) {
      PersistedMessageEntry(:final message) => switch (message.role) {
        ChatMessageRole.user => _UserMessageBubble(text: message.content),
        ChatMessageRole.assistant => _AssistantMessageBlock(
          message: message,
          onTapLink: onTapLink,
        ),
      },
      OutboxMessageEntry(:final outboxMessage) => _UserMessageBubble(
        text: outboxMessage.text,
        outboxStatus: outboxMessage.status,
        onRetry:
            outboxMessage.status == OutboxMessageStatus.failed &&
                onRetryOutboxMessage != null
            ? () => unawaited(
                onRetryOutboxMessage!(outboxMessage.clientMessageId),
              )
            : null,
      ),
    };
  }
}

class _UserMessageBubble extends StatelessWidget {
  const new({required this.text, this.outboxStatus, this.onRetry});

  final String text;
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
    final isQueued = outboxStatus == OutboxMessageStatus.pending;
    final isFailed = outboxStatus == OutboxMessageStatus.failed;
    final isOutlined = isQueued || isFailed;
    final textColor = isOutlined ? colors.ink : colors.bubbleInk;

    final textStyle = isSlashCommandText(text)
        ? ApolloTypography.mono(colors)
              .copyWith(fontSize: 14.5, height: 22 / 14.5, color: textColor)
        : ApolloTypography.message(colors).copyWith(color: textColor);

    final body = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
      child: SelectableText(text, style: textStyle),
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
          color: isFailed ? Colors.transparent : colors.bubble,
          borderRadius: _bubbleRadius,
          border: isFailed ? Border.all(color: colors.alert, width: 1.5) : null,
        ),
        child: body,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
          child: bubble,
        ),
        if (outboxStatus != null) ...[
          const SizedBox(height: 7),
          _OutboxStatusMeta(status: outboxStatus!, onRetry: onRetry),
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
            InkWell(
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
          child: InkWell(
            key: const ValueKey<String>('retry-failed-turn-button'),
            onTap: onRetry == null ? null : () => unawaited(onRetry!()),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              height: 40,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.refresh_rounded, size: 16, color: colors.ink),
                  const SizedBox(width: 8),
                  Text(
                    'Try again',
                    style: ApolloTypography.segmentLabel(colors.ink),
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

class _AssistantMessageBlock extends StatelessWidget {
  const new({required this.message, this.onTapLink});

  final ChatMessage message;
  final ApolloMarkdownLinkHandler? onTapLink;

  @override
  Widget build(BuildContext context) {
    if (message.steps.isEmpty) {
      return ApolloMarkdownBody(data: message.content, onTapLink: onTapLink);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        CompletedActivityFold(
          key: ValueKey<String>('activity-fold-${message.localId}'),
          steps: message.steps,
        ),
        const SizedBox(height: 12),
        ApolloMarkdownBody(data: message.content, onTapLink: onTapLink),
      ],
    );
  }
}

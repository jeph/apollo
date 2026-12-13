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
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/chat/presentation/prompts/prompt_panel.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/inbox/presentation/inbox_card_view.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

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
  final ValueListenable<String>? streamingText;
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
  final SubmitChatMessage onSubmitMessage;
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
  final GlobalKey _listKey = GlobalKey();
  double? _loadingOffset;
  ChatActivePrompt? _interruptedPrompt;

  bool get _inOverlay => widget.onOpenMenu == null;

  @override
  void initState() {
    super.initState();
    widget.streamingText?.addListener(_onStreamingText);
    if (widget.timeline.isNotEmpty || widget.streamingText != null) {
      _scheduleScrollToBottom();
    } else {
      _didInitialScrollToBottom = true;
    }
  }

  @override
  void didUpdateWidget(covariant ConversationScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.streamingText != oldWidget.streamingText) {
      oldWidget.streamingText?.removeListener(_onStreamingText);
      widget.streamingText?.addListener(_onStreamingText);
    }
    final switchedConversation =
        widget.conversation?.id != oldWidget.conversation?.id;
    if (switchedConversation || widget.activePrompt != null) {
      _interruptedPrompt = null;
    } else if (widget.connectionSnapshot.isUnreachable) {
      _interruptedPrompt ??= oldWidget.activePrompt;
    }
    if (switchedConversation) {
      _didInitialScrollToBottom = false;
      _olderLoadInFlight = false;
      _loadingOffset = null;
      _scheduleScrollToBottom();
      return;
    }

    final initialPopulate =
        oldWidget.timeline.isEmpty && widget.timeline.isNotEmpty;
    if (initialPopulate) {
      _scheduleScrollToBottom();
      return;
    }

    if (oldWidget.isLoadingOlderHistory &&
        !widget.isLoadingOlderHistory &&
        _scrollController.hasClients) {
      _loadingOffset = _scrollController.offset;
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
    _keepReadingPosition();

    final grew =
        widget.timeline.length > oldWidget.timeline.length ||
        widget.liveActivitySteps.length > oldWidget.liveActivitySteps.length ||
        widget.activePrompt?.promptId != oldWidget.activePrompt?.promptId ||
        (widget.isWorking && !oldWidget.isWorking) ||
        (widget.failedTurn != null && oldWidget.failedTurn == null);
    final started =
        widget.streamingText != null &&
        widget.streamingText != oldWidget.streamingText;
    if ((grew || started) && _isNearBottom()) {
      _scheduleScrollToBottom();
    }
  }

  void _onStreamingText() {
    if (!_scrollController.hasClients || _scrollController.offset == 0) return;
    if (_isNearBottom()) {
      _scheduleScrollToBottom();
    } else {
      _keepReadingPosition();
    }
  }

  void _keepReadingPosition() {
    if (_inOverlay || _isNearBottom()) return;
    final list = _listKey.currentContext?.findRenderObject();
    if (list is _HistorySliver) list.keepReadingPosition();
  }

  @override
  void dispose() {
    widget.streamingText?.removeListener(_onStreamingText);
    _scrollController.dispose();
    super.dispose();
  }

  bool _isNearBottom() {
    if (!_scrollController.hasClients) {
      return true;
    }
    return _scrollController.position.extentBefore < _autoScrollThreshold;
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
      if (position.pixels != position.minScrollExtent) {
        _scrollController.jumpTo(position.minScrollExtent);
      }
      _didInitialScrollToBottom = true;
    });
  }

  bool _handleScrollNotification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _loadingOffset = null;
    }
    if (notification.depth != 0 ||
        !_didInitialScrollToBottom ||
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
    if (delta <= 0 || notification.metrics.extentAfter > _loadOlderThreshold) {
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
      _TimelineEntryRow() => _TimelineItem(
        key: _MessageKey(row.entry.stableKey, row.fromEnd),
        entry: row.entry,
        isFirst: row.isFirst,
        showDaySeparator: row.showDaySeparator,
        onRetryOutboxMessage: widget.connectionSnapshot.isRelayUnreachable
            ? null
            : widget.onRetryOutboxMessage,
        onTapLink: widget.onTapLink,
      ),
      _LiveActivityTailRow(:final steps, :final activePrompt, :final isFirst) =>
        Padding(
          padding: EdgeInsets.only(top: isFirst ? 0 : 12),
          child: SelectionContainer.disabled(
            child: LiveActivityLine(steps: steps, activePrompt: activePrompt),
          ),
        ),
      _StreamingTailRow(:final streamingText, :final isFirst) => Padding(
        padding: EdgeInsets.only(top: isFirst ? 0 : 12),
        child: ValueListenableBuilder(
          valueListenable: streamingText,
          builder: (context, text, _) => ApolloMarkdownBody(
            key: const ValueKey<String>('streaming-reply'),
            data: text,
            selectable: false,
            streaming: true,
            onTapLink: widget.onTapLink,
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
    final compactInput = ChatTopBar.compactInput(media);
    return Scaffold(
      body: Column(
        children: [
          if (compactInput)
            SizedBox(height: media.padding.top)
          else
            ChatTopBar(
              onOpenMenu: onOpenMenu,
              title: title,
              onStartNewConversation: widget.onStartNewConversation,
            ),
          Expanded(child: _buildThread(rows, compactInput: compactInput)),
        ],
      ),
    );
  }

  Widget _buildThread(_ConversationRows rows, {bool compactInput = false}) {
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
              child: _buildTimeline(rows),
            ),
            _buildBottomPanel(maxPanelHeight),
          ],
        );
      },
    );
  }

  Widget _buildTimeline(_ConversationRows rows) {
    final history = CustomScrollView(
      controller: _scrollController,
      reverse: true,
      shrinkWrap: true,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
          sliver: _HistoryList(
            key: _listKey,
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
      ],
    );
    final list = NotificationListener<ScrollNotification>(
      onNotification: _handleScrollNotification,
      child: isDesktop ? SelectionArea(child: history) : history,
    );
    return _inOverlay
        ? list
        : Align(alignment: Alignment.topCenter, child: list);
  }

  Widget _buildBottomPanel(double maxHeight) {
    final prompt = widget.activePrompt ?? _interruptedPrompt;
    final onRespond = widget.onRespondToPrompt;
    final showPrompt = widget.activePrompt != null && onRespond != null;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Visibility(
          visible: !showPrompt,
          maintainState: true,
          child: _buildComposer(maxHeight),
        ),
        if (prompt != null && onRespond != null)
          Visibility(
            visible: showPrompt,
            maintainState: true,
            child: PromptPanel(
              prompt: prompt,
              connectionSnapshot: widget.connectionSnapshot,
              isSubmitting: widget.isRespondingToPrompt,
              errorText: widget.promptError,
              maxHeight: maxHeight,
              onRespond: onRespond,
            ),
          ),
      ],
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
    if (_startPastMessage || _endPastMessage) text.writeln();
    return SelectedContent(plainText: text.toString());
  }
}

class _HistoryList extends SliverList {
  const new({required super.delegate, super.key});

  @override
  RenderSliverList createRenderObject(BuildContext context) =>
      _HistorySliver(childManager: context as SliverMultiBoxAdaptorElement);
}

class _HistorySliver extends RenderSliverList {
  new({required super.childManager});

  RenderBox? _anchor;
  double? _offset;

  void keepReadingPosition() {
    for (var child = firstChild; child != null; child = childAfter(child)) {
      final end = childScrollOffset(child)! + child.size.height;
      if (end > constraints.scrollOffset) {
        _anchor = child;
        _offset = end;
        return;
      }
    }
  }

  @override
  void performLayout() {
    super.performLayout();
    final anchor = _anchor;
    final offset = _offset;
    _anchor = null;
    _offset = null;
    if (anchor == null ||
        anchor.parent != this ||
        offset == null ||
        geometry?.scrollOffsetCorrection != null) {
      return;
    }
    final next = childScrollOffset(anchor)! + anchor.size.height;
    if (next == offset) return;
    geometry = SliverGeometry(scrollOffsetCorrection: next - offset);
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

final class _ConversationRows {
  new(this.timeline, this.seed);

  final List<ChatTimelineEntry> timeline;
  final InboxCard? seed;
  final _insertions = <(int, _ConversationListRow)>[];

  int get length => timeline.length + _insertions.length;
  bool get isEmpty => length == 0;

  void insert(int index, _ConversationListRow row) =>
      _insertions.add((index, row));
  void add(_ConversationListRow row) => insert(length, row);

  int? findIndex(Key key) {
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
  required List<ActivityStep> liveActivitySteps,
  required ChatActivePrompt? activePrompt,
  required FailedTurnState? failedTurn,
  required bool isWorking,
  required bool isLoadingOlderHistory,
}) {
  final rows = _ConversationRows(timeline, seed);
  if (isLoadingOlderHistory) {
    rows.insert(0, const _OlderHistoryRow());
  } else if (seed != null) {
    rows.insert(0, _InboxSeedRow(seed));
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
  if (streamingText != null) {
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
      _StreamingTailRow(streamingText: streamingText, isFirst: rows.isEmpty),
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

class _TimelineItem extends StatefulWidget {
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
        cached.onTapLink != widget.onTapLink) {
      _content = _TimelineEntryWidget(
        entry: widget.entry,
        onRetryOutboxMessage: widget.onRetryOutboxMessage,
        onTapLink: widget.onTapLink,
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
          _content!,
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
        ChatMessageRole.user => _UserMessageBubble(
          text: message.content,
          attachments: message.attachments.map(AttachmentCard.remote),
        ),
        ChatMessageRole.assistant => _AssistantMessageBlock(
          message: message,
          onTapLink: onTapLink,
        ),
      },
      OutboxMessageEntry(:final outboxMessage) => _UserMessageBubble(
        text: outboxMessage.text,
        attachments: outboxMessage.attachments.map(AttachmentCard.local),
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
  const new({
    required this.text,
    required this.attachments,
    this.outboxStatus,
    this.onRetry,
  });

  final Iterable<AttachmentCard> attachments;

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
    if (isVoiceMessage(text, attachments)) {
      return _withStatus(
        attachments.first.voicePlayer(context),
        maxBubbleWidth,
      );
    }
    final isQueued = outboxStatus == OutboxMessageStatus.pending;
    final isFailed = outboxStatus == OutboxMessageStatus.failed;
    final isOutlined = isQueued || isFailed;
    final textColor = isOutlined ? colors.ink : colors.bubbleInk;

    final textStyle = isSlashCommandText(text)
        ? ApolloTypography.mono(colors)
              .copyWith(fontSize: 14.5, height: 22 / 14.5, color: textColor)
        : ApolloTypography.message(colors).copyWith(color: textColor);

    final message = SelectionContainer.maybeOf(context) != null
        ? Text(text, style: textStyle)
        : SelectableText(text, style: textStyle);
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
          color: isFailed ? Colors.transparent : colors.bubble,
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

class _AssistantMessageBlock extends StatelessWidget {
  const new({required this.message, this.onTapLink});

  final ChatMessage message;
  final ApolloMarkdownLinkHandler? onTapLink;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        if (message.steps.isNotEmpty)
          SelectionContainer.disabled(
            child: CompletedActivityFold(
              key: ValueKey<String>('activity-fold-${message.localId}'),
              steps: message.steps,
            ),
          ),
        if (message.content.isNotEmpty)
          ApolloMarkdownBody(data: message.content, onTapLink: onTapLink),
        if (isVoiceMessage(message.content, message.attachments))
          AttachmentCard.remote(message.attachments.single).voicePlayer(context)
        else
          for (final file in message.attachments) AttachmentCard.remote(file),
      ],
    );
  }
}

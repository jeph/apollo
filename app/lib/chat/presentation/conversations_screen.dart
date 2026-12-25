import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/activity/activity_step_widgets.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_header_icons.dart';
import 'package:apollo/chat/presentation/chat_visibility.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/chat/presentation/conversation_preview.dart';
import 'package:apollo/chat/presentation/conversation_search_results.dart';
import 'package:apollo/chat/presentation/conversation_selection.dart';
import 'package:apollo/chat/presentation/conversation_selection_bar.dart';
import 'package:apollo/chat/presentation/delete_conversations_dialog.dart';
import 'package:apollo/chat/presentation/message_search_controller.dart';
import 'package:apollo/chat/presentation/search_result_text.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:apollo/updates/presentation/update_screen.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

typedef SelectConversationCallback = void Function(
  String conversationId, {
  int? messageId,
});

enum ConversationListLayout { page, sidebar, overlay, card }

class ConversationsScreen extends StatefulWidget {
  const new({
    required this.chatController,
    required this.onSelectConversation,
    required this.onStartNewConversation,
    this.onOpenSettings,
    this.onOpenInbox,
    this.searchFocus,
    this.selection,
    this.surface = ChatSurface.app,
    this.onCloseMenu,
    this.layout = ConversationListLayout.page,
    super.key,
  });

  final ChatController chatController;
  final ChatSurface surface;
  final SelectConversationCallback onSelectConversation;
  final VoidCallback? onOpenInbox;
  final FocusNode? searchFocus;

  /// Outlives this list when it moves between the sidebar and its own page.
  final ConversationSelection? selection;
  final VoidCallback? onCloseMenu;
  final ConversationListLayout layout;
  bool get sidebar =>
      layout == ConversationListLayout.sidebar ||
      layout == ConversationListLayout.overlay;
  bool get card => layout == ConversationListLayout.card;
  final VoidCallback onStartNewConversation;
  final VoidCallback? onOpenSettings;

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen> {
  final TextEditingController _searchController = TextEditingController();
  final GlobalKey<State<StatefulWidget>> _controlsKey = GlobalKey();
  final ScrollController _ownScroll = ScrollController();
  final FocusNode _listFocus = FocusNode(skipTraversal: true);
  late final ConversationSelection _selection =
      widget.selection ?? ConversationSelection();
  String _searchQuery = '';
  late final MessageSearchController _messageSearch;
  late bool _isConnected;

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_handleSearchChanged);
    _messageSearch = MessageSearchController(
      search: (query) => widget.chatController.searchMessages(query),
      searchOlder: (query, {required shown}) =>
          widget.chatController.searchOlderMessages(query, shown: shown),
    );
    _isConnected = widget.chatController.connectionSnapshot.isConnected;
    widget.chatController.conversationListChanges.addListener(
      _handleListChanged,
    );
  }

  @override
  void didUpdateWidget(ConversationsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chatController == widget.chatController) return;
    oldWidget.chatController.conversationListChanges.removeListener(
      _handleListChanged,
    );
    widget.chatController.conversationListChanges.addListener(
      _handleListChanged,
    );
    _handleConnectionChanged();
  }

  @override
  void dispose() {
    widget.chatController.conversationListChanges.removeListener(
      _handleListChanged,
    );
    if (widget.selection == null) _selection.dispose();
    _messageSearch.dispose();
    _listFocus.dispose();
    _ownScroll.dispose();
    _searchController
      ..removeListener(_handleSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _handleSearchChanged() {
    final nextQuery = _searchController.text;
    if (nextQuery == _searchQuery) return;
    setState(() => _searchQuery = nextQuery);
    _messageSearch.updateQuery(nextQuery);
    _scrollToTop();
  }

  void _scrollToTop() {
    final scroll = widget.layout == ConversationListLayout.page
        ? PrimaryScrollController.maybeOf(context)
        : _ownScroll;
    if (scroll != null && scroll.hasClients) scroll.jumpTo(0);
  }

  void _handleListChanged() {
    if (_selection.isActive) {
      _selection.retain({
        for (final conversation in widget.chatController.conversations)
          conversation.id,
      });
    }
    _handleConnectionChanged();
  }

  void _handleConnectionChanged() {
    final isConnected = widget.chatController.connectionSnapshot.isConnected;
    if (isConnected == _isConnected) return;
    _isConnected = isConnected;
    _messageSearch.refresh();
  }

  void _clearSearch() {
    _searchController.clear();
  }

  Future<void> _handleRefresh() async {
    final error = await widget.chatController.syncConversations();
    if (error == null || !mounted) {
      return;
    }
    _showErrorSnackBar(error);
  }

  void _showErrorSnackBar(String message) {
    final colors = context.apolloColors;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          behavior: SnackBarBehavior.floating,
          backgroundColor: colors.raise,
          content: Text(message, style: ApolloTypography.rowValue(colors)),
        ),
      );
  }

  bool _isWorking(Conversation conversation) =>
      widget.chatController.isConversationWorking(conversation.id);

  List<Conversation> get _picked => [
    for (final conversation in widget.chatController.conversations)
      if (_selection.contains(conversation.id)) conversation,
  ];

  List<Conversation> get _listed => [
    for (final entry in _listEntries(
      conversations: widget.chatController.conversations,
      now: widget.chatController.now(),
    ))
      if (entry is _ConversationTileEntry) entry.conversation,
  ];

  void _changeSelection(VoidCallback change) {
    change();
    if (_selection.isActive) {
      if (!_listFocus.hasFocus) _listFocus.requestFocus();
    } else if (isDesktop && _listFocus.hasFocus) {
      _listFocus.unfocus(
        disposition: UnfocusDisposition.previouslyFocusedChild,
      );
    }
  }

  void _handleRowTap(Conversation conversation, MessageMatch? match) {
    final keyboard = HardwareKeyboard.instance;
    final picks =
        _selection.isActive ||
        keyboard.isShiftPressed ||
        (usesCommandKey ? keyboard.isMetaPressed : keyboard.isControlPressed);
    if (picks) return _pick(conversation);
    widget.onSelectConversation(conversation.id, messageId: match?.messageId);
  }

  void _pick(Conversation conversation) => _changeSelection(() {
    if (!HardwareKeyboard.instance.isShiftPressed) {
      return _selection.toggle(conversation.id);
    }
    _selection.extendTo(
      conversation.id,
      visible: [for (final listed in _listed) listed.id],
      from: widget.sidebar ? widget.chatController.activeConversationId : null,
    );
  });

  /// Hermes can't delete a chat it is working on, so picking many skips those.
  Set<String> _pickable(List<Conversation> conversations) {
    final idle = {
      for (final conversation in conversations)
        if (!_isWorking(conversation)) conversation.id,
    };
    if (idle.isNotEmpty) return idle;
    return {for (final conversation in conversations) conversation.id};
  }

  SelectionMarkState _markFor(List<Conversation> conversations) {
    if (_pickable(conversations).every(_selection.contains)) {
      return SelectionMarkState.all;
    }
    return conversations.any((each) => _selection.contains(each.id))
        ? SelectionMarkState.some
        : SelectionMarkState.none;
  }

  void _toggleSection(List<Conversation> conversations) => _changeSelection(
    () => _selection.setAll(
      _pickable(conversations),
      picked: _markFor(conversations) != SelectionMarkState.all,
    ),
  );

  KeyEventResult _handleSelectionKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || !_selection.isActive) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _changeSelection(_selection.clear);
      return KeyEventResult.handled;
    }
    final focused = FocusManager.instance.primaryFocus?.context;
    if (focused?.findAncestorStateOfType<EditableTextState>() != null) {
      return KeyEventResult.ignored;
    }
    if (event.logicalKey == LogicalKeyboardKey.delete ||
        event.logicalKey == LogicalKeyboardKey.backspace) {
      unawaited(_deletePicked());
      return KeyEventResult.handled;
    }
    if (appShortcut(LogicalKeyboardKey.keyA)
        .accepts(event, HardwareKeyboard.instance)) {
      _changeSelection(
        () => _selection.setAll(_pickable(_listed), picked: true),
      );
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _deletePicked() async {
    final picked = _picked;
    final deleting = picked.where((each) => !_isWorking(each)).toList();
    if (deleting.isEmpty ||
        !_isConnected ||
        _selection.deletion == ConversationDeletion.running) {
      return;
    }
    // Folding can replace this list before the answer or the last deletion.
    final selection = _selection;
    final chatController = widget.chatController;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => DeleteConversationsDialog(
        deleting: deleting.map(resolveConversationDisplayTitle).toList(),
        keeping: picked
            .where((each) => !deleting.contains(each))
            .map(resolveConversationDisplayTitle)
            .toList(),
      ),
    );
    if (!(confirmed ?? false)) return;
    final ids = {for (final conversation in deleting) conversation.id};
    selection.startDeletion(ids);
    final failed = await chatController.deleteConversations(ids);
    void finish() => selection.finishDeletion(ids, failed: failed);
    mounted ? _changeSelection(finish) : finish();
  }

  Future<void> _renamePicked() async {
    final conversation = _picked.singleOrNull;
    if (conversation == null) return;
    final renamed = await _openRenameDialog(conversation);
    if (renamed && mounted) _changeSelection(_selection.clear);
  }

  Future<bool> _openRenameDialog(Conversation conversation) async {
    final renamed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => _RenameConversationDialog(
        initialTitle: conversation.title?.trim() ?? '',
        onSubmit: (rawTitle) => widget.chatController.renameConversation(
          conversationId: conversation.id,
          rawTitle: rawTitle,
        ),
      ),
    );
    return renamed ?? false;
  }

  void _deleteOnly(Conversation conversation) {
    _changeSelection(
      () => _selection
        ..clear()
        ..add(conversation.id),
    );
    unawaited(_deletePicked());
  }

  List<_ConversationListEntry> _listEntries({
    required List<Conversation> conversations,
    required DateTime now,
  }) {
    if (_searchQuery.trim().isEmpty) {
      return [
        for (final section in groupConversationsByDate(conversations, now: now))
          ..._section(section.label, section.conversations),
      ];
    }
    final searched = _messageSearch.result;
    final results = ConversationSearchResults.from(
      query: _searchQuery,
      conversations: conversations,
      searched: searched,
    );
    final reach = searched?.reach;
    final onDeviceOnly = reach == MessageSearchReach.deviceOnly;
    final words = WordQuery(_searchQuery);
    return [
      if (onDeviceOnly && !results.isEmpty)
        _PartialSearchEntry(isOffline: !_isConnected),
      ..._section('Conversations', results.byTitle, words, results.matchIn),
      ..._section(
        onDeviceOnly ? 'Messages on this device' : 'Messages',
        results.byMessage,
        words,
        results.matchIn,
      ),
      if (reach == MessageSearchReach.hasMore)
        _MoreResultsEntry(shown: searched!.matches),
      if (reach == MessageSearchReach.interrupted) const _RetryMoreEntry(),
    ];
  }

  Iterable<_ConversationListEntry> _section(
    String label,
    List<Conversation> conversations, [
    WordQuery? words,
    MessageMatch? Function(Conversation)? matchIn,
  ]) sync* {
    if (conversations.isEmpty) return;
    yield _SectionHeaderEntry(label, conversations);
    for (final conversation in conversations) {
      yield _ConversationTileEntry(
        conversation,
        words: words,
        match: matchIn?.call(conversation),
      );
    }
  }

  Widget _emptyMessage(List<Conversation> conversations) {
    if (conversations.isEmpty) {
      return _EmptyConversationsMessage(
        onStartNewConversation: widget.onStartNewConversation,
      );
    }
    final searched = _messageSearch.result;
    if (_messageSearch.isSearching || searched == null) {
      return const _SearchingIndicator();
    }
    return _NoSearchMatchesView(
      query: _searchQuery.trim(),
      warning: searched.reach == MessageSearchReach.deviceOnly
          ? _partialSearchWarning(!_isConnected)
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    final list = VisibleChatBuilder(
      listenable: Listenable.merge([
        widget.chatController.conversationListChanges,
        _messageSearch,
        _selection,
      ]),
      builder: (context) {
        final allConversations = widget.chatController.conversations;
        final now = widget.chatController.now();
        final content = _buildContent(
          allConversations: allConversations,
          items: _listEntries(conversations: allConversations, now: now),
          now: now,
        );
        return PopScope(
          canPop: !_selection.isActive,
          onPopInvokedWithResult: (popped, _) {
            if (!popped) _changeSelection(_selection.clear);
          },
          child: Focus(
            focusNode: _listFocus,
            onKeyEvent: _handleSelectionKey,
            child: _buildLayout(_buildControls(), content),
          ),
        );
      },
    );
    if (widget.card) return list;
    return Scaffold(
      backgroundColor: isDesktop ? context.desktopRailColor : null,
      body: SafeArea(bottom: false, child: list),
    );
  }

  Widget _buildControls() {
    final search = _ConversationsSearchBar(
      controller: _searchController,
      focusNode: widget.searchFocus,
      hasQuery: _searchQuery.isNotEmpty,
      onClear: _clearSearch,
    );
    final inbox = switch (widget.onOpenInbox) {
      final open? => _InboxTile(
        cards: widget.chatController.inboxCards,
        selected: widget.sidebar ? widget.chatController.showingInbox : null,
        onTap: _selection.isActive ? null : open,
      ),
      null => null,
    };
    return Column(
      key: _controlsKey,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (widget.card) ...[
          ?inbox,
          const SizedBox(height: 12),
          search,
        ] else ...[
          _ConversationsHeader(
            onStartNewConversation: widget.onStartNewConversation,
            onOpenSettings: widget.onOpenSettings,
            onCloseMenu: widget.onCloseMenu,
            layout: widget.layout,
          ),
          SizedBox(height: isDesktop ? 16 : 6),
          search,
          ?inbox,
        ],
        const SizedBox(height: 6),
      ],
    );
  }

  Widget _buildLayout(Widget controls, Widget content) {
    final colors = context.apolloColors;
    // Search results come and go, so a card keeps its height meanwhile.
    final fitsContent = widget.card && _searchQuery.isEmpty;
    final bar = _selection.isActive ? _buildSelectionBar() : null;
    final barMargin = MediaQuery.paddingOf(context).bottom + 8;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxHeight < 360;
        final list = Column(
          mainAxisSize: fitsContent ? MainAxisSize.min : MainAxisSize.max,
          children: [
            if (!compact) controls,
            Flexible(
              fit: fitsContent ? FlexFit.loose : FlexFit.tight,
              child: RefreshIndicator(
                color: colors.accent,
                backgroundColor: colors.raise,
                onRefresh: _handleRefresh,
                child: CustomScrollView(
                  controller: widget.layout == ConversationListLayout.page
                      ? null
                      : _ownScroll,
                  shrinkWrap: fitsContent,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (compact) SliverToBoxAdapter(child: controls),
                    content,
                  ],
                ),
              ),
            ),
            if (widget.sidebar)
              SafeArea(top: false, child: _animateBar(bar ?? _buildFooter()))
            else if (bar != null)
              SizedBox(height: barMargin + ConversationSelectionBar.height),
          ],
        );
        if (widget.sidebar) return list;
        return Stack(
          fit: StackFit.passthrough,
          children: [
            list,
            Positioned(
              left: 8,
              right: 8,
              bottom: barMargin,
              child: _animateBar(bar),
            ),
          ],
        );
      },
    );
  }

  Widget? _buildFooter() {
    final openSettings = widget.onOpenSettings;
    if (openSettings == null) return null;
    return _SidebarFooter(
      connection: widget.chatController.connectionSnapshot.state,
      onOpenSettings: openSettings,
    );
  }

  Widget _animateBar(Widget? bar) => AnimatedSwitcher(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    switchInCurve: Curves.easeOutCubic,
    switchOutCurve: Curves.easeInCubic,
    transitionBuilder: (child, animation) => FadeTransition(
      opacity: animation,
      child: SlideTransition(
        position: animation.drive(
          Tween(begin: const Offset(0, 0.4), end: Offset.zero),
        ),
        child: child,
      ),
    ),
    child: bar ?? const SizedBox.shrink(),
  );

  Widget _buildSelectionBar() {
    final picked = _picked;
    final single = picked.singleOrNull;
    final deletion = _selection.deletion;
    final isDeleting = deletion == ConversationDeletion.running;
    final canDelete = _isConnected && !isDeleting && !picked.every(_isWorking);
    final SelectionNote? note;
    if (isDeleting) {
      note = (text: 'Deleting…', isError: false);
    } else if (!_isConnected) {
      note = (text: 'Hermes is offline', isError: false);
    } else if (deletion == ConversationDeletion.failed) {
      note = (text: 'Not deleted', isError: true);
    } else if (!canDelete) {
      note = (text: 'Hermes is working', isError: false);
    } else {
      note = null;
    }
    final bar = ConversationSelectionBar(
      title: single == null
          ? '${picked.length} selected'
          : resolveConversationDisplayTitle(single),
      note: note,
      deleteLabel: deletion == ConversationDeletion.failed
          ? 'Try again'
          : 'Delete',
      compact: widget.sidebar,
      onClear: () => _changeSelection(_selection.clear),
      onRename: single == null || isDeleting
          ? null
          : () => unawaited(_renamePicked()),
      onDelete: canDelete ? () => unawaited(_deletePicked()) : null,
    );
    if (!widget.sidebar) return bar;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: bar,
    );
  }

  Widget _buildSectionHeader(_SectionHeaderEntry section) {
    final colors = context.apolloColors;
    final style = ApolloTypography.sectionLabel(colors);
    return _SectionHeader(
      label: section.label,
      style: isDesktop
          ? style.copyWith(fontSize: 12, color: colors.ink2)
          : style,
      padding: isDesktop
          ? const EdgeInsets.fromLTRB(16, 13, 16, 5)
          : EdgeInsets.fromLTRB(
              widget.card ? 8 : 12,
              widget.card ? 11 : 21,
              widget.card ? 8 : 12,
              5,
            ),
      mark: _selection.isActive ? _markFor(section.conversations) : null,
      onToggle: () => _toggleSection(section.conversations),
    );
  }

  Widget _buildContent({
    required List<Conversation> allConversations,
    required List<_ConversationListEntry> items,
    required DateTime now,
  }) {
    if (items.isEmpty) {
      final message = _emptyMessage(allConversations);
      if (widget.card && _searchQuery.isEmpty) {
        return SliverPadding(
          padding: const EdgeInsets.fromLTRB(0, 18, 0, 28),
          sliver: SliverToBoxAdapter(child: message),
        );
      }
      return SliverLayoutBuilder(
        builder: (_, constraints) {
          final remaining =
              constraints.viewportMainAxisExtent -
              constraints.precedingScrollExtent;
          return SliverToBoxAdapter(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: remaining > 0 ? remaining : 0,
              ),
              child: message,
            ),
          );
        },
      );
    }

    final sidebar = widget.sidebar;
    final inset = sidebar && !isDesktop
        ? 10.0
        : widget.card
        ? 8.0
        : 12.0;
    final selecting = _selection.isActive;
    final activeId = widget.chatController.activeConversationId;
    return SliverPadding(
      padding: EdgeInsets.fromLTRB(
        inset,
        0,
        inset,
        selecting ? 12 : MediaQuery.paddingOf(context).bottom + 20,
      ),
      sliver: SliverList.builder(
        itemCount: items.length,
        itemBuilder: (context, index) => switch (items[index]) {
          final _SectionHeaderEntry section => _buildSectionHeader(section),
          _PartialSearchEntry(:final isOffline) => Padding(
            padding: EdgeInsets.fromLTRB(
              sidebar || widget.card ? 0 : 12,
              isDesktop ? 14 : 16,
              sidebar || widget.card ? 0 : 12,
              0,
            ),
            child: _PartialSearchNotice(isOffline: isOffline),
          ),
          _MoreResultsEntry(:final shown) => _MoreResultsLoader(
            key: ObjectKey(shown),
            onShown: () => unawaited(_messageSearch.loadMore()),
          ),
          _RetryMoreEntry() => _RetryMoreResults(
            onRetry: _messageSearch.retryLoadingMore,
          ),
          _ConversationTileEntry(
            :final conversation,
            :final words,
            :final match,
          ) =>
            _ConversationListTile(
              key: ValueKey<String>('conversation-row-${conversation.id}'),
              visibility: widget.chatController.visibility,
              surface: widget.surface,
              showAvatar: widget.card,
              conversation: conversation,
              words: words,
              match: match,
              now: now,
              selected: sidebar ? activeId == conversation.id : null,
              isPicked: selecting ? _selection.contains(conversation.id) : null,
              isUnread: widget.chatController.isConversationUnread(
                conversation.id,
              ),
              waitingPrompt: widget.chatController.waitingPromptFor(
                conversation.id,
              ),
              isWorking: widget.chatController.isConversationWorking(
                conversation.id,
              ),
              streamingText: widget.chatController.streamingTextFor(
                conversation.id,
              ),
              liveActivitySteps: widget.chatController.liveActivityStepsFor(
                conversation.id,
              ),
              onTap: () => _handleRowTap(conversation, match),
              onTogglePicked: () => _pick(conversation),
              onPick: () =>
                  _changeSelection(() => _selection.add(conversation.id)),
              onRename: () => unawaited(_openRenameDialog(conversation)),
              onDelete: () => _deleteOnly(conversation),
            ),
        },
      ),
    );
  }
}

sealed class _ConversationListEntry {
  const new();
}

final class _SectionHeaderEntry extends _ConversationListEntry {
  const new(this.label, this.conversations);

  final String label;
  final List<Conversation> conversations;
}

final class _ConversationTileEntry extends _ConversationListEntry {
  const new(this.conversation, {this.words, this.match});

  final Conversation conversation;
  final WordQuery? words;
  final MessageMatch? match;
}

final class _PartialSearchEntry extends _ConversationListEntry {
  const new({required this.isOffline});

  final bool isOffline;
}

final class _MoreResultsEntry extends _ConversationListEntry {
  const new({required this.shown});

  final List<MessageMatch> shown;
}

final class _RetryMoreEntry extends _ConversationListEntry {
  const new();
}

class _SectionHeader extends StatelessWidget {
  const new({
    required this.label,
    required this.style,
    required this.padding,
    required this.mark,
    required this.onToggle,
  });

  final String label;
  final TextStyle style;
  final EdgeInsets padding;

  /// Null while nothing is picked.
  final SelectionMarkState? mark;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final mark = this.mark;
    final row = Padding(
      padding: padding,
      child: ConstrainedBox(
        constraints: BoxConstraints(minHeight: SelectionMark.size),
        child: Row(
          children: [
            Expanded(child: Text(label, style: style)),
            if (mark != null) SelectionMark(state: mark),
          ],
        ),
      ),
    );
    if (mark == null) return row;
    return Semantics(
      container: true,
      label: 'Select all, $label',
      checked: mark == SelectionMarkState.all,
      mixed: mark == SelectionMarkState.some,
      onTap: onToggle,
      excludeSemantics: true,
      child: ApolloInkWell(onTap: onToggle, child: row),
    );
  }
}

class _ConversationsHeader extends StatelessWidget {
  const new({
    required this.onStartNewConversation,
    required this.onOpenSettings,
    required this.onCloseMenu,
    required this.layout,
  });

  final VoidCallback onStartNewConversation;
  final VoidCallback? onOpenSettings;
  final VoidCallback? onCloseMenu;
  final ConversationListLayout layout;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    if (layout != ConversationListLayout.page) {
      final persistent = layout == ConversationListLayout.sidebar;
      return Container(
        height: 56,
        decoration: isDesktop
            ? BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.line)),
              )
            : null,
        padding: const EdgeInsets.only(left: 20, right: 14),
        child: Row(
          children: [
            const _ApolloLogo(size: 24),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Apollo',
                style: ApolloTypography.barTitle(colors).copyWith(
                  fontSize: 17,
                  letterSpacing: -0.6,
                  fontWeight: FontWeight.w700,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (onCloseMenu case final close?)
              ApolloRoundIconButton(
                tooltip: persistent
                    ? 'Collapse sidebar'
                    : 'Close conversations',
                onPressed: close,
                icon: persistent
                    ? const ChatHeaderIcon.collapse()
                    : const Icon(Icons.close_rounded),
              ),
          ],
        ),
      );
    }
    final heading = ApolloTypography.heading(colors);
    return SizedBox(
      height: 60,
      child: Padding(
        padding: EdgeInsets.fromLTRB(onCloseMenu == null ? 24 : 14, 6, 14, 0),
        child: Row(
          children: [
            if (onCloseMenu case final close?) ...[
              ApolloRoundIconButton(
                tooltip: 'Close conversations',
                onPressed: close,
                icon: const Icon(Icons.close_rounded),
              ),
              const SizedBox(width: 8),
            ],
            Expanded(
              child: onCloseMenu != null
                  ? FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Conversations',
                        style: heading.copyWith(
                          fontSize: 26,
                          letterSpacing: -1,
                        ),
                      ),
                    )
                  : Text(
                      'Conversations',
                      style: heading,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
            ),
            if (onOpenSettings case final openSettings?) ...[
              const SizedBox(width: 8),
              NewConversationButton(onPressed: onStartNewConversation),
              const SizedBox(width: 8),
              UpdateSettingsButton(onPressed: openSettings),
            ],
          ],
        ),
      ),
    );
  }
}

class _SidebarFooter extends StatelessWidget {
  const new({required this.connection, required this.onOpenSettings});

  final ChatGatewayConnectionState connection;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final (status, dotStyle) = switch (connection) {
      ChatGatewayConnectionState.connected => (
        'Online',
        ApolloHermesDotStyle.accent,
      ),
      ChatGatewayConnectionState.connecting => (
        'Connecting',
        ApolloHermesDotStyle.muted,
      ),
      ChatGatewayConnectionState.disconnected => (
        'Offline',
        ApolloHermesDotStyle.outline,
      ),
    };
    return Container(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: colors.line)),
      ),
      padding: const EdgeInsets.fromLTRB(28, 8, 14, 8),
      child: Row(
        children: [
          ApolloHermesDot(style: dotStyle),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              status,
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.ink2, fontSize: 12),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          UpdateSettingsButton(onPressed: onOpenSettings),
        ],
      ),
    );
  }
}

class _ConversationsSearchBar extends StatelessWidget {
  const new({
    required this.controller,
    required this.hasQuery,
    required this.focusNode,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final FocusNode? focusNode;
  final VoidCallback onClear;

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (isComposing(controller.value)) {
      return KeyEventResult.skipRemainingHandlers;
    }
    if (event is! KeyDownEvent ||
        event.logicalKey != LogicalKeyboardKey.escape ||
        !hasQuery) {
      return KeyEventResult.ignored;
    }
    onClear();
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    onKeyEvent: _handleKey,
    child: _buildField(context),
  );

  Widget _buildField(BuildContext context) {
    final colors = context.apolloColors;
    if (isDesktop) {
      final style = ApolloTypography.body(colors).copyWith(fontSize: 13);
      final outline = OutlineInputBorder(
        borderRadius: BorderRadius.circular(13),
        borderSide: BorderSide(color: colors.line2),
      );
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: TextField(
          controller: controller,
          focusNode: focusNode,
          textInputAction: TextInputAction.search,
          style: style,
          cursorColor: colors.accent,
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: colors.bg,
            hintText: 'Search conversations',
            hintStyle: style.copyWith(color: colors.ink2),
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            prefixIcon: Icon(
              Icons.search_rounded,
              size: 18,
              color: colors.ink2,
            ),
            prefixIconConstraints: const BoxConstraints(minWidth: 38),
            suffixIconConstraints: const BoxConstraints(maxHeight: 36),
            suffixIcon: hasQuery
                ? IconButton(
                    tooltip: 'Clear search',
                    onPressed: onClear,
                    icon: const Icon(Icons.close_rounded, size: 16),
                  )
                : Padding(
                    padding: const EdgeInsets.only(right: 12),
                    child: Text(
                      usesCommandKey ? '⌘L' : 'Ctrl+L',
                      style: ApolloTypography.mono(colors)
                          .copyWith(fontSize: 12),
                    ),
                  ),
            enabledBorder: outline,
            focusedBorder: outline.copyWith(
              borderSide: BorderSide(color: colors.accent, width: 2),
            ),
          ),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Container(
        height: 46,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          color: colors.sunk,
          borderRadius: BorderRadius.circular(23),
        ),
        child: Row(
          children: [
            Icon(Icons.search_rounded, size: 20, color: colors.ink3),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.search,
                style: ApolloTypography.body(colors),
                cursorColor: colors.accent,
                decoration: InputDecoration(
                  hintText: 'Search',
                  hintStyle: ApolloTypography.body(colors)
                      .copyWith(color: colors.ink3),
                  isDense: true,
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  errorBorder: InputBorder.none,
                  focusedErrorBorder: InputBorder.none,
                  contentPadding: EdgeInsets.zero,
                ),
              ),
            ),
            if (hasQuery)
              IconButton(
                tooltip: 'Clear search',
                onPressed: onClear,
                visualDensity: VisualDensity.compact,
                padding: EdgeInsets.zero,
                constraints: const BoxConstraints.tightFor(
                  width: 32,
                  height: 32,
                ),
                icon: Icon(Icons.close_rounded, size: 18, color: colors.ink3),
              ),
          ],
        ),
      ),
    );
  }
}

class _ApolloLogo extends StatelessWidget {
  const new({required this.size, this.brightness});

  final double size;
  final Brightness? brightness;

  @override
  Widget build(BuildContext context) {
    final background = brightness ?? Theme.of(context).brightness;
    return Image.asset(
      background == Brightness.dark
          ? 'assets/branding/apollo_dark.png'
          : 'assets/branding/apollo_light.png',
      width: size,
      height: size,
      excludeFromSemantics: true,
    );
  }
}

class _InboxAvatar extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    if (isDesktop) return const _ApolloLogo(size: 20);
    return Container(
      width: 44,
      height: 44,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: ApolloColors.mocha.bg,
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: ApolloColors.mocha.line),
      ),
      child: const _ApolloLogo(size: 28, brightness: Brightness.dark),
    );
  }
}

class _InboxTile extends StatelessWidget {
  const new({required this.cards, required this.selected, required this.onTap});

  final List<InboxCard> cards;
  final bool? selected;

  /// Null while conversations are picked.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) =>
      Opacity(opacity: onTap == null ? 0.4 : 1, child: _buildTile(context));

  Widget _buildTile(BuildContext context) {
    final colors = context.apolloColors;
    final latest = cards.lastOrNull;
    final unread = cards.where((card) => !card.isRead).length;
    final radius = isDesktop
        ? BorderRadius.circular(13)
        : ApolloRadii.cardBorder;
    final selectedColor = isDesktop ? colors.wash : colors.sunk;
    final baseColor = isDesktop ? colors.bg : colors.wash;
    return Padding(
      padding: isDesktop
          ? const EdgeInsets.fromLTRB(16, 12, 16, 0)
          : const EdgeInsets.fromLTRB(14, 12, 14, 0),
      child: Material(
        color: (selected ?? false) ? selectedColor : baseColor,
        borderRadius: radius,
        child: Semantics(
          button: true,
          enabled: onTap != null,
          selected: selected,
          child: ApolloInkWell(
            key: const ValueKey<String>('inbox-row'),
            borderRadius: radius,
            onTap: onTap,
            child: Padding(
              padding: isDesktop
                  ? const EdgeInsets.symmetric(horizontal: 13, vertical: 10)
                  : const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  const _InboxAvatar(),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Inbox',
                          style: ApolloTypography.barTitle(colors)
                              .copyWith(fontSize: isDesktop ? 14 : null),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (latest != null)
                          _ConversationPreviewLine(
                            prefix: '${latest.displayTitle} · ',
                            text: deriveMessagePreview(latest.content),
                          ),
                      ],
                    ),
                  ),
                  if (unread > 0) ...[
                    const SizedBox(width: 13),
                    Container(
                      constraints: const BoxConstraints(
                        minWidth: 24,
                        minHeight: 24,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 7),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: colors.accent,
                        borderRadius: ApolloRadii.buttonBorder,
                      ),
                      child: Text(
                        '$unread',
                        key: const ValueKey<String>('inbox-unread-count'),
                        semanticsLabel: '$unread unread',
                        style: ApolloTypography.caption(colors).copyWith(
                          color: colors.accentInk,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConversationListTile extends StatefulWidget {
  const new({
    required this.visibility,
    required this.surface,
    required this.showAvatar,
    required this.conversation,
    required this.now,
    required this.selected,
    required this.isPicked,
    required this.isWorking,
    required this.isUnread,
    required this.waitingPrompt,
    required this.onTap,
    required this.onTogglePicked,
    required this.onPick,
    required this.onRename,
    required this.onDelete,
    this.streamingText,
    this.liveActivitySteps,
    this.words,
    this.match,
    super.key,
  });

  final WordQuery? words;
  final MessageMatch? match;
  final ChatVisibility visibility;
  final ChatSurface surface;
  final bool showAvatar;
  final Conversation conversation;
  final DateTime now;

  /// Whether this is the open chat, or null in a list that shows no open chat.
  final bool? selected;

  /// Null while nothing in the list is picked.
  final bool? isPicked;
  final bool isWorking;
  final bool isUnread;
  final ChatActivePrompt? waitingPrompt;
  final ValueListenable<String>? streamingText;
  final ValueListenable<List<ActivityStep>>? liveActivitySteps;
  final VoidCallback onTap;
  final VoidCallback onTogglePicked;
  final VoidCallback onPick;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  @override
  State<_ConversationListTile> createState() => _ConversationListTileState();
}

class _ConversationListTileState extends State<_ConversationListTile> {
  bool _isHovered = false;

  void _pick() {
    widget.onPick();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(
        context,
        alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
      );
    });
  }

  Widget? _buildPreview(ChatActivePrompt? prompt) {
    final _ConversationListTile(
      :conversation,
      :isUnread,
      :isWorking,
      :liveActivitySteps,
      :match,
      :streamingText,
      :words,
    ) = widget;
    if (match != null) return MessageMatchSnippet(match: match);
    if (prompt != null) {
      return _ConversationPreviewLine(
        text: formatActivePromptLiveLabel(prompt),
        plain: true,
        isWorking: isDesktop,
        isUnread: isUnread,
        icon: activityStepIconDataForKind(resolveActivePromptIconKind(prompt)),
      );
    }
    if (isWorking) {
      final steps = liveActivitySteps ?? noLiveActivitySteps;
      return VisibleChatBuilder(
        listenable: steps,
        select: () => _workingPreview(steps.value),
        builder: (context) {
          final (:icon, :label) = _workingPreview(steps.value);
          if (streamingText != null) {
            return ViewportTickerMode(
              child: VisibleChatBuilder(
                listenable: streamingText,
                builder: (context) => _ConversationPreviewLine(
                  text: deriveMessagePreview(streamingText.value),
                  icon: icon,
                  isWorking: true,
                ),
              ),
            );
          }
          return _ConversationPreviewLine(
            text: label,
            plain: true,
            icon: icon,
            isWorking: true,
          );
        },
      );
    }
    final preview = conversation.latestMessagePreview?.trim();
    if (preview == null || preview.isEmpty) {
      return null;
    }
    final title = conversation.title?.trim();
    if (title == null || title.isEmpty) {
      return null;
    }
    if (words != null) return HighlightedPreview(text: preview, words: words);
    return _ConversationPreviewLine(text: preview, isUnread: isUnread);
  }

  static ({IconData icon, String label}) _workingPreview(
    List<ActivityStep> steps,
  ) {
    final step = resolveCurrentLiveActivityStep(steps);
    return (
      icon: activityStepIconDataFor(step),
      label: step == null
          ? 'Hermes is working...'
          : formatLiveActivityLabel(step),
    );
  }

  @override
  Widget build(BuildContext context) {
    final conversation = widget.conversation;
    final prompt = widget.waitingPrompt;
    final isPicked = widget.isPicked;
    final timestamp = formatConversationListTimestamp(
      widget.match?.sentAt ?? conversation.updatedAt,
      now: widget.now,
    );

    final radius = BorderRadius.circular(isDesktop ? 13 : 18);
    final showWorking = widget.isWorking && prompt == null;
    final tile = Semantics(
      button: true,
      selected: widget.selected,
      checked: isPicked,
      onLongPressHint: 'Select',
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        const CustomSemanticsAction(label: 'Rename conversation'):
            widget.onRename,
        const CustomSemanticsAction(label: 'Delete conversation'):
            widget.onDelete,
      },
      child: Material(
        color: _background(context.apolloColors),
        borderRadius: radius,
        child: ApolloInkWell(
          onTap: widget.onTap,
          onLongPress: _pick,
          onSecondaryTap: _pick,
          onHover: isDesktop
              ? (hovered) => setState(() => _isHovered = hovered)
              : null,
          borderRadius: radius,
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: isDesktop
                  ? 16
                  : widget.showAvatar
                  ? 8
                  : 12,
            ),
            child: _ConversationTileContent(
              showAvatar: widget.showAvatar,
              conversation: conversation,
              words: widget.words,
              preview: _buildPreview(prompt),
              timestamp: timestamp,
              mark: _buildMark(),
              isWorking: showWorking,
              isUnread: widget.isUnread,
            ),
          ),
        ),
      ),
    );
    final spaced = Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: tile,
    );
    if (!showWorking) return spaced;
    return PreviewVisibility(
      visibility: widget.visibility,
      conversationId: conversation.id,
      surface: widget.surface,
      child: spaced,
    );
  }

  Color _background(ApolloColors colors) {
    final isPicked = widget.isPicked;
    if (isPicked ?? false) return colors.wash;
    if (!(widget.selected ?? false)) return Colors.transparent;
    return isDesktop && isPicked == null ? colors.wash : colors.sunk;
  }

  Widget? _buildMark() {
    if (widget.isPicked case final isPicked?) {
      return SelectionMark(
        state: isPicked ? SelectionMarkState.all : SelectionMarkState.none,
      );
    }
    if (!_isHovered) return null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      excludeFromSemantics: true,
      onTap: widget.onTogglePicked,
      child: const SelectionMark(state: SelectionMarkState.none),
    );
  }
}

class _ConversationTileContent extends StatelessWidget {
  const new({
    required this.showAvatar,
    required this.conversation,
    required this.preview,
    required this.timestamp,
    required this.mark,
    required this.isWorking,
    required this.isUnread,
    this.words,
  });

  final bool showAvatar;
  final Conversation conversation;
  final WordQuery? words;
  final Widget? preview;
  final String timestamp;
  final Widget? mark;
  final bool isWorking;
  final bool isUnread;

  @override
  Widget build(BuildContext context) {
    final details = _details(context.apolloColors);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: isDesktop ? 8 : 10),
      child: !showAvatar
          ? details
          : Row(
              children: [
                ConversationAvatar(conversation: conversation, diameter: 42),
                const SizedBox(width: 12),
                Expanded(child: details),
              ],
            ),
    );
  }

  Widget _details(ApolloColors colors) {
    final style = ApolloTypography.body(colors).copyWith(
      fontSize: isDesktop ? 14 : null,
      fontWeight: isUnread ? FontWeight.w600 : FontWeight.w500,
      height: isDesktop ? 1.5 : 22 / 16,
    );
    final title = switch (words) {
      null => ConversationPreview.title(conversation, style: style),
      final words => HighlightedText(
        parts: words.highlight(resolveConversationDisplayTitle(conversation)),
        style: style,
      ),
    };
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              title,
              if (preview case final line?) ...[
                const SizedBox(height: 1),
                line,
              ],
            ],
          ),
        ),
        const SizedBox(width: 12),
        ConstrainedBox(
          constraints: BoxConstraints(minWidth: SelectionMark.size),
          child: _trailing(colors),
        ),
      ],
    );
  }

  Widget _trailing(ApolloColors colors) {
    final mark = this.mark;
    // A row with only a title has no second line for the mark.
    if (mark != null && preview == null) return mark;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          timestamp,
          style: ApolloTypography.caption(colors).copyWith(
            fontWeight: FontWeight.w400,
            fontSize: isDesktop ? 12 : null,
            color: isDesktop ? colors.ink2 : null,
          ),
        ),
        if (mark != null) ...[
          const SizedBox(height: 2),
          mark,
        ] else if (isWorking) ...[
          const SizedBox(height: 7),
          const _WorkingIndicator(),
        ] else if (isUnread) ...[
          const SizedBox(height: 9),
          Icon(
            Icons.circle,
            size: 8,
            color: colors.accent,
            semanticLabel: 'Unread',
          ),
        ],
      ],
    );
  }
}

class _WorkingIndicator extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final color = context.apolloColors.accent;
    if (MediaQuery.disableAnimationsOf(context)) {
      return Icon(
        Icons.hourglass_top_rounded,
        size: 14,
        color: color,
        semanticLabel: 'Working',
      );
    }
    return ViewportTickerMode(
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: 14,
          child: AmbientAnimation(
            period: CircularProgressIndicator.defaultAnimationDuration,
            // Rebuilding below the LayoutBuilder of the page would lay out and
            // paint the whole page again, so the indicator gets its own.
            builder: (phase) => LayoutBuilder(
              // The indicator would draw every frame with its own ticker.
              builder: (context, _) => TickerMode(
                enabled: false,
                child: CircularProgressIndicator(
                  controller: phase,
                  color: color,
                  backgroundColor: color.withValues(alpha: 0.25),
                  strokeWidth: 2,
                  strokeCap: StrokeCap.round,
                  semanticsLabel: 'Working',
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ConversationPreviewLine extends StatelessWidget {
  const new({
    required this.text,
    this.prefix = '',
    this.plain = false,
    this.icon,
    this.isWorking = false,
    this.isUnread = false,
  });

  final String prefix;
  final bool plain;
  final String text;
  final IconData? icon;
  final bool isWorking;
  final bool isUnread;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final color = isWorking
        ? colors.accent
        : isUnread
        ? colors.ink
        : colors.ink2;
    final label = ConversationPreview(
      text: text,
      prefix: prefix,
      plain: plain,
      streaming: isWorking,
      style: ApolloTypography.rowValue(colors).copyWith(
        fontSize: isDesktop ? 12.5 : 14.5,
        height: 20 / (isDesktop ? 12.5 : 14.5),
        color: color,
      ),
    );
    if (icon == null) return label;
    return Row(
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 6),
        Expanded(child: label),
      ],
    );
  }
}

class _EmptyConversationsMessage extends StatelessWidget {
  const new({required this.onStartNewConversation});

  final VoidCallback onStartNewConversation;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No conversations yet',
              style: ApolloTypography.title(colors),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Start a new conversation to talk with Hermes.',
              style: ApolloTypography.rowValue(colors),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: 240,
              child: ApolloButton(
                label: 'New conversation',
                icon: const ChatHeaderIcon.compose(),
                variant: ApolloButtonVariant.soft,
                onPressed: onStartNewConversation,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _partialSearchWarning(bool isOffline) => isOffline
    ? 'Hermes is offline. Older messages may be missing.'
    : "Couldn't search all messages. Older ones may be missing.";

class _PartialSearchNotice extends StatelessWidget {
  const new({required this.isOffline});

  final bool isOffline;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(13),
      ),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 16, color: colors.ink2),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              _partialSearchWarning(isOffline),
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.ink2),
            ),
          ),
        ],
      ),
    );
  }
}

class _SearchingIndicator extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SizedBox.square(
        dimension: 20,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          color: context.apolloColors.ink3,
          semanticsLabel: 'Searching',
        ),
      ),
    );
  }
}

class _MoreResultsLoader extends StatefulWidget {
  const new({required this.onShown, super.key});

  final VoidCallback onShown;

  @override
  State<_MoreResultsLoader> createState() => _MoreResultsLoaderState();
}

class _MoreResultsLoaderState extends State<_MoreResultsLoader> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onShown();
    });
  }

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 18),
    child: _SearchingIndicator(),
  );
}

class _RetryMoreResults extends StatelessWidget {
  const new({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        children: [
          Text(
            "Couldn't load more results.",
            style: ApolloTypography.caption(colors)
                .copyWith(color: colors.ink2),
          ),
          TextButton(onPressed: onRetry, child: const Text('Try again')),
        ],
      ),
    );
  }
}

class _NoSearchMatchesView extends StatelessWidget {
  const new({required this.query, required this.warning});

  final String query;
  final String? warning;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'No matching conversations',
              style: ApolloTypography.title(colors),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Nothing matched "$query".',
              style: ApolloTypography.rowValue(colors),
              textAlign: TextAlign.center,
            ),
            if (warning case final warning?) ...[
              const SizedBox(height: 8),
              Text(
                warning,
                style: ApolloTypography.caption(colors),
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _RenameConversationDialog extends StatefulWidget {
  const new({required this.initialTitle, required this.onSubmit});

  final String initialTitle;
  final Future<String?> Function(String rawTitle) onSubmit;

  @override
  State<_RenameConversationDialog> createState() =>
      _RenameConversationDialogState();
}

class _RenameConversationDialogState extends State<_RenameConversationDialog> {
  late final TextEditingController _controller;
  String? _errorText;
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialTitle);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_isSubmitting) {
      return;
    }
    final rawTitle = _controller.text;
    final localError = conversationTitleValidationError(rawTitle);
    if (localError != null) {
      setState(() => _errorText = localError);
      return;
    }

    setState(() {
      _isSubmitting = true;
      _errorText = null;
    });
    final error = await widget.onSubmit(rawTitle);
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop(true);
      return;
    }
    setState(() {
      _isSubmitting = false;
      _errorText = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return AlertDialog(
      backgroundColor: colors.raise,
      shape: const RoundedRectangleBorder(
        borderRadius: ApolloRadii.dialogBorder,
      ),
      title: Text('Rename conversation', style: ApolloTypography.title(colors)),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _controller,
            autofocus: true,
            enabled: !_isSubmitting,
            maxLength: maxConversationTitleLength,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => unawaited(_submit()),
            onChanged: (_) {
              if (_errorText != null) {
                setState(() => _errorText = null);
              }
            },
            style: ApolloTypography.body(colors),
            cursorColor: colors.accent,
            decoration: InputDecoration(
              hintText: 'Conversation title',
              hintStyle: ApolloTypography.body(colors)
                  .copyWith(color: colors.ink3),
              filled: true,
              fillColor: colors.sunk,
              counterStyle: ApolloTypography.caption(colors),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(18),
                borderSide: BorderSide.none,
              ),
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 14,
              ),
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 8),
            Text(
              _errorText!,
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.alert),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: ApolloTypography.quietButtonLabel(colors.ink2),
          ),
        ),
        TextButton(
          onPressed: _isSubmitting ? null : () => unawaited(_submit()),
          child: Text(
            _isSubmitting ? 'Saving...' : 'Save',
            style: ApolloTypography.quietButtonLabel(colors.accent)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

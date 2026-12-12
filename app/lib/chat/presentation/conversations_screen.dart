import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/chat/presentation/activity/activity_step_detail_sheet.dart';
import 'package:apollo/chat/presentation/activity/activity_step_formatting.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:flutter/semantics.dart';
import 'package:material_ui/material_ui.dart';

typedef RenameConversationCallback = Future<String?> Function(
  String conversationId,
  String rawTitle,
);
typedef DeleteConversationCallback = Future<String?> Function(
  String conversationId,
);

class ConversationsScreen extends StatefulWidget {
  const new({
    required this.chatController,
    required this.onSelectConversation,
    required this.onStartNewConversation,
    required this.onOpenSettings,
    this.onOpenInbox,
    super.key,
  });

  final ChatController chatController;
  final ValueChanged<String> onSelectConversation;
  final VoidCallback? onOpenInbox;
  final VoidCallback onStartNewConversation;
  final VoidCallback onOpenSettings;

  @override
  State<ConversationsScreen> createState() => _ConversationsScreenState();
}

class _ConversationsScreenState extends State<ConversationsScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _searchController.addListener(_handleSearchChanged);
  }

  @override
  void dispose() {
    _searchController
      ..removeListener(_handleSearchChanged)
      ..dispose();
    super.dispose();
  }

  void _handleSearchChanged() {
    final nextQuery = _searchController.text;
    if (nextQuery != _searchQuery) {
      setState(() => _searchQuery = nextQuery);
    }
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

  Future<void> _openConversationActions(Conversation conversation) async {
    final action = await showModalBottomSheet<_ConversationAction>(
      context: context,
      backgroundColor: context.apolloColors.bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(ApolloRadii.dialog),
        ),
      ),
      builder: (sheetContext) => _ConversationActionSheet(
        title: resolveConversationDisplayTitle(conversation),
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case _ConversationAction.rename:
        await _openRenameDialog(conversation);
      case _ConversationAction.delete:
        await _openDeleteDialog(conversation);
    }
  }

  Future<void> _openRenameDialog(Conversation conversation) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _RenameConversationDialog(
        initialTitle: conversation.title?.trim() ?? '',
        onSubmit: (rawTitle) => widget.chatController.renameConversation(
          conversationId: conversation.id,
          rawTitle: rawTitle,
        ),
      ),
    );
  }

  Future<void> _openDeleteDialog(Conversation conversation) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => _DeleteConversationDialog(
        conversationTitle: resolveConversationDisplayTitle(conversation),
        onConfirm: () =>
            widget.chatController.deleteConversation(conversation.id),
      ),
    );
  }

  List<Conversation> _filterConversations(List<Conversation> conversations) {
    final normalizedQuery = _searchQuery.trim().toLowerCase();
    if (normalizedQuery.isEmpty) {
      return conversations;
    }
    return conversations
        .where((conversation) {
          final title = resolveConversationDisplayTitle(conversation)
              .toLowerCase();
          final preview =
              conversation.latestMessagePreview?.toLowerCase() ?? '';
          return title.contains(normalizedQuery) ||
              preview.contains(normalizedQuery);
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: widget.chatController,
          builder: (context, _) {
            final allConversations = widget.chatController.conversations;
            final filtered = _filterConversations(allConversations);
            final now = widget.chatController.now();
            final sections = groupConversationsByDate(filtered, now: now);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _ConversationsHeader(
                  onStartNewConversation: widget.onStartNewConversation,
                  onOpenSettings: widget.onOpenSettings,
                ),
                const SizedBox(height: 6),
                _ConversationsSearchBar(
                  controller: _searchController,
                  hasQuery: _searchQuery.isNotEmpty,
                  onClear: _clearSearch,
                ),
                if (widget.onOpenInbox case final open?)
                  _InboxTile(
                    cards: widget.chatController.inboxCards,
                    onTap: open,
                  ),
                const SizedBox(height: 6),
                Expanded(
                  child: _buildBody(
                    allConversations: allConversations,
                    sections: sections,
                    now: now,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildBody({
    required List<Conversation> allConversations,
    required List<ConversationDateSection> sections,
    required DateTime now,
  }) {
    if (allConversations.isEmpty) {
      return _EmptyConversationsView(
        onStartNewConversation: widget.onStartNewConversation,
        onRefresh: _handleRefresh,
      );
    }
    if (sections.isEmpty) {
      return _NoSearchMatchesView(query: _searchQuery.trim());
    }

    final colors = context.apolloColors;
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.raise,
      onRefresh: _handleRefresh,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: EdgeInsets.fromLTRB(
          24,
          0,
          24,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        children: [
          for (final section in sections) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 22, 0, 6),
              child: Text(
                section.label,
                style: ApolloTypography.sectionLabel(colors),
              ),
            ),
            for (final conversation in section.conversations)
              _ConversationListTile(
                key: ValueKey<String>('conversation-row-${conversation.id}'),
                conversation: conversation,
                now: now,
                isUnread: widget.chatController.isConversationUnread(
                  conversation.id,
                ),
                activePrompt: widget.chatController.activePromptFor(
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
                onTap: () => widget.onSelectConversation(conversation.id),
                onOpenActions: () =>
                    unawaited(_openConversationActions(conversation)),
                onRename: () => unawaited(_openRenameDialog(conversation)),
                onDelete: () => unawaited(_openDeleteDialog(conversation)),
              ),
          ],
        ],
      ),
    );
  }
}

enum _ConversationAction { rename, delete }

class _ConversationsHeader extends StatelessWidget {
  const new({
    required this.onStartNewConversation,
    required this.onOpenSettings,
  });

  final VoidCallback onStartNewConversation;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return SizedBox(
      height: 60,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 6, 14, 0),
        child: Row(
          children: [
            Expanded(
              child: Text(
                'Conversations',
                style: ApolloTypography.heading(colors),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            ApolloRoundIconButton(
              tooltip: 'New conversation',
              onPressed: onStartNewConversation,
              icon: const Icon(Icons.edit_outlined),
            ),
            const SizedBox(width: 8),
            ApolloRoundIconButton(
              tooltip: 'Settings',
              onPressed: onOpenSettings,
              icon: const Icon(Icons.tune_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationsSearchBar extends StatelessWidget {
  const new({
    required this.controller,
    required this.hasQuery,
    required this.onClear,
  });

  final TextEditingController controller;
  final bool hasQuery;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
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

class _InboxTile extends StatelessWidget {
  const new({required this.cards, required this.onTap});

  final List<InboxCard> cards;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final latest = cards.lastOrNull;
    final unread = cards.where((card) => !card.isRead).length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 0),
      child: Material(
        color: colors.wash,
        borderRadius: ApolloRadii.cardBorder,
        child: Semantics(
          button: true,
          child: InkWell(
            key: const ValueKey<String>('inbox-row'),
            borderRadius: ApolloRadii.cardBorder,
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              child: Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: ApolloColors.mocha.bg,
                      borderRadius: BorderRadius.circular(13),
                      border: Border.all(color: ApolloColors.mocha.line),
                    ),
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: ApolloColors.mocha.accent,
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Inbox', style: ApolloTypography.barTitle(colors)),
                        if (latest != null)
                          _ConversationPreviewLine(
                            text:
                                '${latest.displayTitle} · '
                                '${deriveMessagePreview(latest.content)}',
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

class _ConversationListTile extends StatelessWidget {
  const new({
    required this.conversation,
    required this.now,
    required this.isWorking,
    required this.isUnread,
    required this.activePrompt,
    required this.onTap,
    required this.onOpenActions,
    required this.onRename,
    required this.onDelete,
    this.streamingText,
    this.liveActivitySteps = const [],
    super.key,
  });

  final Conversation conversation;
  final DateTime now;
  final bool isWorking;
  final bool isUnread;
  final ChatActivePrompt? activePrompt;
  final String? streamingText;
  final List<ActivityStep> liveActivitySteps;
  final VoidCallback onTap;
  final VoidCallback onOpenActions;
  final VoidCallback onRename;
  final VoidCallback onDelete;

  Widget? _buildPreview() {
    final prompt = activePrompt;
    if (prompt != null && prompt.kind.isTurnBound) {
      return _ConversationPreviewLine(
        text: formatActivePromptLiveLabel(prompt),
        isUnread: isUnread,
        icon: activityStepIconDataForKind(resolveActivePromptIconKind(prompt)),
      );
    }
    if (isWorking) {
      final live = streamingText?.trim();
      final step = resolveCurrentLiveActivityStep(liveActivitySteps);
      final text = switch (live) {
        final value? when value.isNotEmpty => deriveMessagePreview(value),
        _ when step != null => formatLiveActivityLabel(step),
        _ => 'Hermes is working...',
      };
      return _ConversationPreviewLine(
        text: text,
        icon: activityStepIconDataFor(step),
        isWorking: true,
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
    return _ConversationPreviewLine(text: preview, isUnread: isUnread);
  }

  @override
  Widget build(BuildContext context) {
    final title = resolveConversationDisplayTitle(conversation);
    final timestamp = formatConversationListTimestamp(
      conversation.updatedAt,
      now: now,
    );

    return Semantics(
      button: true,
      customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
        const CustomSemanticsAction(label: 'Rename conversation'): onRename,
        const CustomSemanticsAction(label: 'Delete conversation'): onDelete,
      },
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          onLongPress: onOpenActions,
          onSecondaryTap: onOpenActions,
          borderRadius: BorderRadius.circular(14),
          child: _ConversationTileContent(
            title: title,
            preview: _buildPreview(),
            timestamp: timestamp,
            isUnread: isUnread,
          ),
        ),
      ),
    );
  }
}

class _ConversationTileContent extends StatelessWidget {
  const new({
    required this.title,
    required this.preview,
    required this.timestamp,
    required this.isUnread,
  });

  final String title;
  final Widget? preview;
  final String timestamp;
  final bool isUnread;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: ApolloTypography.body(colors)
                      .copyWith(fontWeight: FontWeight.w600, height: 22 / 16),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                if (preview case final line?) ...[
                  const SizedBox(height: 1),
                  line,
                ],
              ],
            ),
          ),
          const SizedBox(width: 12),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                timestamp,
                style: ApolloTypography.caption(colors)
                    .copyWith(fontWeight: FontWeight.w400),
              ),
              if (isUnread) ...[
                const SizedBox(height: 9),
                Icon(
                  Icons.circle,
                  size: 8,
                  color: colors.accent,
                  semanticLabel: 'Unread',
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ConversationPreviewLine extends StatelessWidget {
  const new({
    required this.text,
    this.icon,
    this.isWorking = false,
    this.isUnread = false,
  });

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
    final label = Text(
      text,
      style: ApolloTypography.rowValue(colors)
          .copyWith(fontSize: 14.5, height: 20 / 14.5, color: color),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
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

class _EmptyConversationsView extends StatelessWidget {
  const new({required this.onStartNewConversation, required this.onRefresh});

  final VoidCallback onStartNewConversation;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return RefreshIndicator(
      color: colors.accent,
      backgroundColor: colors.raise,
      onRefresh: onRefresh,
      child: LayoutBuilder(
        builder: (context, constraints) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: constraints.maxHeight),
              child: _EmptyConversationsMessage(
                onStartNewConversation: onStartNewConversation,
              ),
            ),
          );
        },
      ),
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

class _NoSearchMatchesView extends StatelessWidget {
  const new({required this.query});

  final String query;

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
          ],
        ),
      ),
    );
  }
}

class _ConversationActionSheet extends StatelessWidget {
  const new({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Text(
                title,
                style: ApolloTypography.barTitle(colors),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            ApolloGroupedCard(
              rows: [
                _ActionSheetRow(
                  icon: Icons.drive_file_rename_outline_rounded,
                  label: 'Rename',
                  color: colors.ink,
                  onTap: () =>
                      Navigator.of(context).pop(_ConversationAction.rename),
                ),
                _ActionSheetRow(
                  icon: Icons.delete_outline_rounded,
                  label: 'Delete',
                  color: colors.alert,
                  onTap: () =>
                      Navigator.of(context).pop(_ConversationAction.delete),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ApolloButton(
              label: 'Cancel',
              variant: ApolloButtonVariant.quiet,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionSheetRow extends StatelessWidget {
  const new({
    required this.icon,
    required this.label,
    required this.color,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 14),
            Text(
              label,
              style: ApolloTypography.body(colors)
                  .copyWith(color: color, fontWeight: FontWeight.w500),
            ),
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
      Navigator.of(context).pop();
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

class _DeleteConversationDialog extends StatefulWidget {
  const new({required this.conversationTitle, required this.onConfirm});

  final String conversationTitle;
  final Future<String?> Function() onConfirm;

  @override
  State<_DeleteConversationDialog> createState() =>
      _DeleteConversationDialogState();
}

class _DeleteConversationDialogState extends State<_DeleteConversationDialog> {
  String? _errorText;
  bool _isDeleting = false;

  Future<void> _confirm() async {
    if (_isDeleting) {
      return;
    }
    setState(() {
      _isDeleting = true;
      _errorText = null;
    });
    final error = await widget.onConfirm();
    if (!mounted) {
      return;
    }
    if (error == null) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _isDeleting = false;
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
      title: Text(
        'Delete conversation?',
        style: ApolloTypography.title(colors),
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '"${widget.conversationTitle}" will be deleted from Hermes '
            'and this phone.',
            style: ApolloTypography.rowValue(colors),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: 12),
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
          onPressed: _isDeleting ? null : () => Navigator.of(context).pop(),
          child: Text(
            'Cancel',
            style: ApolloTypography.quietButtonLabel(colors.ink2),
          ),
        ),
        TextButton(
          onPressed: _isDeleting ? null : () => unawaited(_confirm()),
          child: Text(
            _isDeleting ? 'Deleting...' : 'Delete',
            style: ApolloTypography.quietButtonLabel(colors.alert)
                .copyWith(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }
}

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/domain/chat_commands.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_connection_banner.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/chat_top_bar.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/chat/presentation/conversation_preview.dart';
import 'package:material_ui/material_ui.dart';

class NewConversationScreen extends StatelessWidget {
  const new({
    required this.now,
    required this.recentConversations,
    required this.onOpenMenu,
    required this.onOpenConversation,
    required this.onSubmitMessage,
    this.slashCommands = const [],
    this.connectionSnapshot = const ChatConnectionSnapshot.connected(),
    this.composerError,
    super.key,
  });

  final DateTime now;
  final List<Conversation> recentConversations;
  final VoidCallback onOpenMenu;
  final ValueChanged<String> onOpenConversation;
  final SubmitChatMessage onSubmitMessage;
  final List<SlashCommand> slashCommands;
  final ChatConnectionSnapshot connectionSnapshot;
  final String? composerError;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, constraints) {
          final shift = (592 - constraints.maxHeight).clamp(0.0, 100.0);
          return Stack(
            children: [
              Positioned(
                right: -104,
                top: -84 - shift * 1.5,
                child: const _AccentHalo(),
              ),
              ChatPane(
                header: ChatTopBar(onOpenMenu: onOpenMenu),
                child: Column(
                  children: [
                    ChatColumn(
                      child: ChatConnectionBanner(
                        snapshot: connectionSnapshot,
                        now: now,
                      ),
                    ),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) =>
                            _buildContent(constraints, 112 - shift),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildContent(BoxConstraints constraints, double spacing) {
    final gutter = ChatColumn.gutter(constraints.maxWidth);
    final localNow = now.toLocal();
    final visibleRecent = recentConversations
        .take(recentConversationsPreviewLimit)
        .toList(growable: false);

    return Column(
      children: [
        Expanded(
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(gutter, spacing, gutter, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _GreetingHeader(localNow: localNow),
                if (visibleRecent.isNotEmpty) ...[
                  const SizedBox(height: 32),
                  _RecentConversationsSection(
                    conversations: visibleRecent,
                    now: localNow,
                    onSelect: onOpenConversation,
                  ),
                ],
              ],
            ),
          ),
        ),
        ChatColumn(
          child: ConstrainedBox(
            constraints: constraints.loosen(),
            child: ChatComposer(
              connectionSnapshot: connectionSnapshot,
              slashCommands: slashCommands,
              onSubmit: onSubmitMessage,
              errorText: composerError,
            ),
          ),
        ),
      ],
    );
  }
}

class _AccentHalo extends StatelessWidget {
  const new();

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return IgnorePointer(
      child: Container(
        width: 300,
        height: 300,
        decoration: BoxDecoration(
          color: colors.accent,
          shape: BoxShape.circle,
          boxShadow: [BoxShadow(color: colors.halo, spreadRadius: 44)],
        ),
      ),
    );
  }
}

class _GreetingHeader extends StatelessWidget {
  const new({required this.localNow});

  final DateTime localNow;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            formatLongCalendarDate(localNow),
            style: ApolloTypography.body(colors).copyWith(
              fontSize: 15,
              fontWeight: FontWeight.w500,
              color: colors.ink2,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            formatTimeOfDayGreeting(localNow),
            style: ApolloTypography.greeting(colors),
          ),
        ],
      ),
    );
  }
}

class _RecentConversationsSection extends StatelessWidget {
  const new({
    required this.conversations,
    required this.now,
    required this.onSelect,
  });

  final List<Conversation> conversations;
  final DateTime now;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Text(
              'Pick up where you left off',
              style: ApolloTypography.sectionLabel(colors),
            ),
          ),
          ApolloGroupedCard(
            rows: [
              for (final conversation in conversations)
                ApolloInkWell(
                  onTap: () => onSelect(conversation.id),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 11,
                    ),
                    child: Row(
                      children: [
                        ConversationAvatar(
                          conversation: conversation,
                          diameter: 30,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ConversationPreview.title(
                            conversation,
                            style: ApolloTypography.body(colors)
                                .copyWith(fontWeight: FontWeight.w500),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Text(
                          formatConversationTimestamp(
                            conversation.updatedAt,
                            now: now,
                          ),
                          style: ApolloTypography.caption(colors).copyWith(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

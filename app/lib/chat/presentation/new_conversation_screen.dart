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

class const NewConversationScreen({
  required final DateTime now,
  required final List<Conversation> recentConversations,
  required final VoidCallback onOpenMenu,
  required final ValueChanged<String> onOpenConversation,
  required final SubmitChatMessage onSubmitMessage,
  final List<SlashCommand> slashCommands = const [],
  final ChatConnectionSnapshot connectionSnapshot =
      const ChatConnectionSnapshot.connected(),
  final String? composerError,
  super.key,
}) extends StatelessWidget {
  bool hidesTopBar(BuildContext context) => ChatTopBar.isHidden(
    MediaQuery.of(context),
    below: ChatTopBar.newChatHeight,
  );

  @override
  Widget build(BuildContext context) {
    final header = hidesTopBar(context)
        ? SizedBox(height: MediaQuery.paddingOf(context).top)
        : ChatTopBar(onOpenMenu: onOpenMenu);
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
                header: header,
                child: ChatConnectionOverlay(
                  snapshot: connectionSnapshot,
                  now: now,
                  child: LayoutBuilder(
                    builder: (context, constraints) =>
                        _buildContent(constraints, 112 - shift),
                  ),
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

class const _AccentHalo() extends StatelessWidget {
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

class const _GreetingHeader({required final DateTime localNow})
    extends StatelessWidget {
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

class const _RecentConversationsSection({
  required final List<Conversation> conversations,
  required final DateTime now,
  required final ValueChanged<String> onSelect,
}) extends StatelessWidget {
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
                  isButton: true,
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

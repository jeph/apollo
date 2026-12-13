import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/markdown/apollo_markdown_body.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:material_ui/material_ui.dart';

class InboxCardView extends StatelessWidget {
  const new({required this.card, this.onOpen, this.onTapLink, super.key});

  final InboxCard card;
  final VoidCallback? onOpen;
  final ApolloMarkdownLinkHandler? onTapLink;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final local = card.createdAt.toLocal();
    final label = ApolloTypography.sectionLabel(colors);
    return Material(
      color: colors.wash,
      borderRadius: ApolloRadii.cardBorder,
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 15, 20, onOpen == null ? 10 : 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const ApolloHermesDot(connected: true),
                const SizedBox(width: 8),
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      card.displayTitle,
                      style: label.copyWith(color: colors.ink),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.4,
                  ),
                  child: Text(
                    formatClockTime(local),
                    textAlign: TextAlign.end,
                    style: label.copyWith(
                      color: colors.ink2,
                      fontWeight: FontWeight.w400,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            ApolloMarkdownBody(data: card.content, onTapLink: onTapLink),
            if (onOpen case final open?) _CardAction(card: card, onOpen: open),
          ],
        ),
      ),
    );
  }
}

class InboxDayHeader extends StatelessWidget {
  const new({required this.createdAt, required this.now, super.key});

  final DateTime createdAt;
  final DateTime? now;

  String get _label {
    final current = now;
    if (current != null) {
      switch (classifyConversationDateBucket(createdAt, now: current)) {
        case ConversationDateBucket.today:
          return 'Today';
        case ConversationDateBucket.yesterday:
          return 'Yesterday';
        case ConversationDateBucket.earlier:
          break;
      }
    }
    return formatLongCalendarDate(createdAt.toLocal());
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 14),
    child: Text(
      _label,
      textAlign: TextAlign.center,
      style: ApolloTypography.caption(context.apolloColors),
    ),
  );
}

class _CardAction extends StatelessWidget {
  const new({required this.card, required this.onOpen});

  final InboxCard card;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final continued = card.conversationId != null;
    final color = continued ? colors.ink2 : colors.accent;
    final action = continued ? 'Continued in a thread' : 'Reply';
    return Semantics(
      button: true,
      child: ApolloInkWell(
        key: ValueKey<String>('inbox-open-${card.cardId}'),
        onTap: onOpen,
        borderRadius: ApolloRadii.switchTrackBorder,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              if (!continued) ...[
                Icon(Icons.reply_rounded, size: 18, color: color),
                const SizedBox(width: 6),
              ],
              Flexible(
                child: Text(
                  action,
                  semanticsLabel: '$action, ${card.displayTitle}',
                  style: ApolloTypography.sectionLabel(colors).copyWith(
                    color: color,
                    fontWeight: continued ? FontWeight.w500 : FontWeight.w600,
                  ),
                ),
              ),
              if (continued)
                Icon(Icons.chevron_right_rounded, size: 18, color: color),
            ],
          ),
        ),
      ),
    );
  }
}

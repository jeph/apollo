import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:material_ui/material_ui.dart';

/// Returns the chosen conversation id, an empty string for a new chat, or null
/// when dismissed.
Future<String?> pickConversation(
  BuildContext context,
  ChatController controller, {
  required String title,
}) => showModalBottomSheet<String>(
  context: context,
  useSafeArea: true,
  isScrollControlled: true,
  backgroundColor: context.apolloColors.bg,
  builder: (_) => _Picker(controller: controller, title: title),
);

class ShareDestinationButton extends StatelessWidget {
  const new({
    required this.share,
    required this.onError,
    required this.enabled,
    super.key,
  });
  final ShareDraft share;
  final ValueChanged<String> onError;
  final bool enabled;

  Future<void> _choose(BuildContext context) async {
    final controller = share.controller;
    final page = controller.page;
    final choice = await pickConversation(
      context,
      controller,
      title: 'Send to',
    );
    if (choice == null || !context.mounted || page.share != share) return;
    final error = controller.moveShare(page, choice.isEmpty ? null : choice);
    if (error != null) onError(error);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final controller = share.controller;
    final current = controller.activeConversation;
    final title = current != null
        ? resolveConversationDisplayTitle(current)
        : controller.activeConversationId == null
        ? 'New chat'
        : 'Conversation';
    return Align(
      alignment: Alignment.centerLeft,
      child: OutlinedButton(
        style: OutlinedButton.styleFrom(
          side: BorderSide(color: colors.line2),
          padding: const EdgeInsets.symmetric(horizontal: 10),
          minimumSize: const Size(0, 38),
        ),
        onPressed: enabled ? () => unawaited(_choose(context)) : null,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 7,
          children: [
            Text('To', style: TextStyle(color: colors.ink2)),
            if (current == null) const Icon(Icons.edit_outlined, size: 17),
            Flexible(
              child: Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: colors.ink,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            const Icon(Icons.expand_more_rounded, size: 18),
          ],
        ),
      ),
    );
  }
}

class _Picker extends StatefulWidget {
  const new({required this.controller, required this.title});
  final ChatController controller;
  final String title;
  @override
  State<_Picker> createState() => _PickerState();
}

class _PickerState extends State<_Picker> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final height =
        media.size.height - media.viewInsets.bottom - media.padding.vertical;
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: height.clamp(0.0, 500.0),
          child: ListenableBuilder(
            listenable: widget.controller.conversationListChanges,
            builder: (context, _) => _list(),
          ),
        ),
      ),
    );
  }

  bool _matches(Conversation chat) =>
      resolveConversationDisplayTitle(chat).toLowerCase().contains(_query) ||
      (chat.latestMessagePreview?.toLowerCase().contains(_query) ?? false);

  Widget _list() {
    final controller = widget.controller;
    final drafts = controller.drafts;
    final all = controller.conversations;
    final results = _query.isEmpty
        ? all
        : all.where(_matches).toList(growable: false);
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      itemCount: results.length + (results.isEmpty ? 2 : 1),
      itemBuilder: (context, index) {
        if (index == 0) return _header();
        if (results.isEmpty) {
          return const Padding(
            padding: EdgeInsets.all(12),
            child: Text('No conversations found'),
          );
        }
        final chat = results[index - 1];
        return _choice(chat, drafts[chat.id]);
      },
    );
  }

  Widget _header() {
    final colors = context.apolloColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                widget.title,
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Close picker',
              onPressed: () => Navigator.pop(context),
              icon: const Icon(Icons.close_rounded),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: TextField(
            onChanged: (value) =>
                setState(() => _query = value.trim().toLowerCase()),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'Search conversations',
              isDense: true,
              filled: true,
              fillColor: colors.sunk,
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(28)),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        _choice(null, null),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 18, 0, 6),
          child: Text(
            _query.isEmpty ? 'Recent' : 'Results',
            style: TextStyle(color: colors.ink2, fontWeight: FontWeight.w600),
          ),
        ),
      ],
    );
  }

  Widget _choice(Conversation? chat, ChatPage? draft) {
    final colors = context.apolloColors;
    final selected = chat?.id == widget.controller.activeConversationId;
    final title = chat == null
        ? 'New chat'
        : resolveConversationDisplayTitle(chat);
    final preview = draft == null
        ? chat?.latestMessagePreview
        : draft.draft.isEmpty
        ? draft.draftAttachments.firstOrNull?.name ?? 'Shared item'
        : _excerpt(draft.draft);
    return Material(
      color: selected ? colors.wash : Colors.transparent,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => Navigator.pop(context, chat?.id ?? ''),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            spacing: 12,
            children: [
              if (chat == null)
                CircleAvatar(
                  radius: 19,
                  backgroundColor: colors.sunk,
                  child: Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: colors.accent,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: colors.ink,
                      ),
                    ),
                    if (preview != null && (draft != null || preview != title))
                      Text.rich(
                        TextSpan(
                          children: [
                            if (draft != null)
                              TextSpan(
                                text: 'Draft  ',
                                style: TextStyle(
                                  color: colors.accent,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            TextSpan(text: preview),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: colors.ink2),
                      ),
                  ],
                ),
              ),
              if (selected)
                Icon(
                  Icons.check_rounded,
                  semanticLabel: 'Selected',
                  color: colors.accent,
                )
              else if (chat != null &&
                  MediaQuery.textScalerOf(context).scale(12) < 16)
                Text(
                  formatConversationListTimestamp(
                    chat.updatedAt,
                    now: widget.controller.now(),
                  ),
                  style: TextStyle(fontSize: 12, color: colors.ink2),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

String _excerpt(String text) => text.length <= 180
    ? text
    : '${String.fromCharCodes(text.runes.take(180))}…';

Widget _textPreview(String text) {
  const size = 2048;
  if (text.length <= size) {
    return SingleChildScrollView(child: SelectableText(text));
  }
  int boundary(int index) {
    if (index >= text.length) return text.length;
    return (text.codeUnitAt(index) & 0xfc00) == 0xdc00 ? index - 1 : index;
  }

  return ListView.builder(
    itemCount: (text.length + size - 1) ~/ size,
    itemBuilder: (context, index) => SelectableText(
      text.substring(boundary(index * size), boundary((index + 1) * size)),
    ),
  );
}

class SharedTextCard extends StatelessWidget {
  const new({required this.text, required this.onRemove, super.key});
  final String text;
  final VoidCallback? onRemove;
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final excerpt = _excerpt(text);
    final link = RegExp(
      r'^https?://\S+$',
      caseSensitive: false,
    ).hasMatch(excerpt);
    final title = link ? 'Shared link' : 'Selected text';
    return Material(
      color: colors.raise,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: colors.line2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          Expanded(
            child: InkWell(
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: Text(title),
                  content: SizedBox(width: 420, child: _textPreview(text)),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'),
                    ),
                  ],
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  spacing: 12,
                  children: [
                    Icon(
                      link ? Icons.link : Icons.format_quote_rounded,
                      color: colors.accent,
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            excerpt,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: colors.ink2, fontSize: 14),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Remove shared text',
            onPressed: onRemove,
            icon: const Icon(Icons.close_rounded, size: 18),
          ),
        ],
      ),
    );
  }
}

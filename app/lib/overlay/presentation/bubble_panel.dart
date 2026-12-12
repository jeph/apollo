import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:apollo/overlay/presentation/bubble_thread.dart';
import 'package:material_ui/material_ui.dart';

class BubblePanel extends StatefulWidget {
  const new({
    required this.controller,
    required this.panelKey,
    required this.switcher,
    required this.onSelect,
    required this.onOpenInbox,
    required this.onDismiss,
    required this.onLayout,
    super.key,
  });
  final ChatController controller;
  final GlobalKey panelKey;
  final bool switcher;
  final ValueChanged<String?> onSelect;
  final VoidCallback onOpenInbox;
  final VoidCallback onDismiss;
  final VoidCallback onLayout;

  @override
  State<BubblePanel> createState() => _BubblePanelState();
}

class _PanelSurface extends StatelessWidget {
  const new({
    required this.closing,
    required this.transparent,
    required this.child,
  });

  final bool closing;
  final bool transparent;
  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : Duration(milliseconds: closing ? 180 : 220),
    curve: Curves.easeOutCubic,
    tween: Tween(begin: 0.86, end: closing ? 0.86 : 1),
    builder: (_, scale, child) => Transform.scale(
      scale: scale,
      alignment: Alignment.topCenter,
      child: child,
    ),
    child: Material(
      color: transparent ? Colors.transparent : context.apolloColors.bg,
      borderRadius: BorderRadius.circular(32),
      clipBehavior: Clip.antiAlias,
      child: child,
    ),
  );
}

class _BubblePanelState extends State<BubblePanel> {
  bool _full = false;
  bool _closing = false;
  double _drag = 0;
  ChatController get _chat => widget.controller;
  bool get _thread =>
      !widget.switcher &&
      (_chat.activeConversationId != null || _chat.activeInboxCard != null);
  bool get _new => !_thread && !_chat.showingInbox && !widget.switcher;

  void _endDrag(DragEndDetails details) {
    final velocity = details.primaryVelocity ?? 0;
    if (_drag < -24 || velocity < -320) {
      setState(() => _full = true);
      return;
    }
    if (_drag > 24 || velocity > 320) _back();
  }

  void _back() {
    if (_full) {
      setState(() => _full = false);
      return;
    }
    _dismiss();
  }

  void _dismiss() {
    if (_closing) return;
    setState(() => _closing = true);
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final bottom = math.max(media.viewInsets.bottom, media.padding.bottom);
    final space = media.size.height - bottom - media.padding.top;
    final strip = space < 180 ? 0.0 : 80.0;
    final available = math.max<double>(0, space - strip);
    final limit = _full || available < 400
        ? available
        : math.min(
            available,
            media.size.height *
                (widget.switcher || _chat.showingInbox ? 0.68 : 0.54),
          );
    widget.onLayout();
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _back();
      },
      child: Stack(
        children: [
          Positioned.fill(
            child: GestureDetector(
              onTap: _dismiss,
              child: ColoredBox(color: context.apolloColors.scrim),
            ),
          ),
          Positioned(
            left: media.padding.left + 8,
            right: media.padding.right + 8,
            bottom: bottom,
            child: Align(
              alignment: Alignment.bottomLeft,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: 720, maxHeight: limit),
                child: SizeChangedLayoutNotifier(
                  key: widget.panelKey,
                  child: MediaQuery(
                    data: media.copyWith(
                      size: Size(
                        math.min(
                          720,
                          media.size.width - media.padding.horizontal - 16,
                        ),
                        limit,
                      ),
                      padding: EdgeInsets.zero,
                      viewInsets: EdgeInsets.zero,
                      viewPadding: EdgeInsets.zero,
                    ),
                    child: _PanelSurface(
                      closing: _closing,
                      transparent: _new,
                      child: _content(limit),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _content(double limit) {
    if (widget.switcher) {
      return ConversationsScreen(
        chatController: _chat,
        onSelectConversation: widget.onSelect,
        onOpenInbox: widget.onOpenInbox,
        onStartNewConversation: () => widget.onSelect(null),
      );
    }
    if (_chat.showingInbox) {
      return InboxScreen(
        cards: _chat.inboxCards,
        now: _chat.now(),
        onOpenMenu: () => widget.onSelect(''),
        onStartNewConversation: () => widget.onSelect(null),
        onOpenCard: _chat.openInboxCard,
        onRead: (id) => unawaited(_chat.markInboxRead(id)),
      );
    }
    if (_new) {
      return ChatComposer(
        placeholder: 'Ask Hermes anything',
        connectionSnapshot: _chat.connectionSnapshot,
        onSubmit: _chat.submitMessage,
        slashCommands: _chat.slashCommands,
        errorText: _chat.composerError,
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (limit > 155)
          Semantics(
            button: true,
            label: _full ? 'Collapse thread' : 'Expand thread',
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onVerticalDragStart: (_) => _drag = 0,
              onVerticalDragUpdate: (details) => _drag += details.delta.dy,
              onVerticalDragEnd: _endDrag,
              onTap: () => setState(() => _full = !_full),
              child: SizedBox(
                width: double.infinity,
                height: 32,
                child: Center(
                  child: Container(
                    width: 40,
                    height: 5,
                    decoration: BoxDecoration(
                      color: context.apolloColors.line2,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
              ),
            ),
          ),
        Flexible(
          child: BubbleThread(
            key: ObjectKey(_chat.page),
            controller: _chat,
            expanded: _full && limit > 200,
          ),
        ),
      ],
    );
  }
}

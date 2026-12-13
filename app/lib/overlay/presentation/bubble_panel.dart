import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/inbox/presentation/inbox_screen.dart';
import 'package:apollo/overlay/domain/bubble_platform.dart' show BubbleAnchor;
import 'package:apollo/overlay/presentation/bubble_thread.dart';
import 'package:material_ui/material_ui.dart';

class BubblePanel extends StatefulWidget {
  const new({
    required this.controller,
    required this.panelKey,
    required this.anchor,
    required this.switcher,
    required this.onSelect,
    required this.onOpenInbox,
    required this.onDismiss,
    required this.onLayout,
    super.key,
  });
  final ChatController controller;
  final GlobalKey panelKey;
  final BubbleAnchor anchor;
  final bool switcher;
  final ValueChanged<String?> onSelect;
  final VoidCallback onOpenInbox;
  final VoidCallback onDismiss;
  final VoidCallback onLayout;

  @override
  State<BubblePanel> createState() => _BubblePanelState();
}

class _BubblePanelState extends State<BubblePanel> {
  bool _full = false;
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
    widget.onDismiss();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final safe = media.viewPadding;
    final bottom =
        media.size.height - math.max(media.viewInsets.bottom, safe.bottom);
    final space = bottom - safe.top;
    final strip = space < 180 ? 0.0 : 80.0;
    final available = math.max<double>(0, space - strip);
    final center =
        safe.top + (media.size.height - safe.vertical) * widget.anchor.fraction;
    final minTop = safe.top + strip;
    final minHeight = math.min<double>(available, 340);
    final top = _full
        ? minTop
        : (center + strip / 2)
              .clamp(minTop, math.max(minTop, bottom - minHeight))
              .toDouble();
    final width = math.min<double>(
      720,
      media.size.width - safe.horizontal - 16,
    );
    final limit = math.max<double>(0, bottom - top);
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
              onTap: widget.onDismiss,
              behavior: HitTestBehavior.opaque,
            ),
          ),
          Positioned(
            left: widget.anchor.right ? null : safe.left + 8,
            right: widget.anchor.right ? safe.right + 8 : null,
            top: top,
            width: width,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: limit),
              child: MediaQuery(
                data: media.copyWith(
                  size: Size(width, limit),
                  padding: EdgeInsets.zero,
                  viewInsets: EdgeInsets.zero,
                  viewPadding: EdgeInsets.zero,
                ),
                child: Material(
                  color: context.apolloColors.bg,
                  borderRadius: BorderRadius.circular(32),
                  clipBehavior: Clip.antiAlias,
                  child: _reveal(
                    AnimatedSize(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 200),
                      alignment: Alignment.topCenter,
                      curve: Curves.easeOutCubic,
                      child: SizeChangedLayoutNotifier(
                        key: widget.panelKey,
                        child: _content(limit),
                      ),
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

  Widget _reveal(Widget child) {
    if (widget.switcher || MediaQuery.disableAnimationsOf(context)) {
      return child;
    }
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: const Duration(milliseconds: 210),
      curve: Curves.easeOutCubic,
      builder: (_, progress, child) => Align(
        alignment: Alignment.topCenter,
        heightFactor: progress,
        child: child,
      ),
      child: child,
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

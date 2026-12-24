import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const double _edge = 4;
const double _pitch = AssistantRowCircle.size + 9;
const double _targetSize = 72;
const double _targetMargin = 18;
const double _captureRadius = 54;
const double _releaseRadius = 68;

final class _Drag {
  new({
    required this.chat,
    required this.start,
    required this.grip,
    required this.keyboard,
    required this.bottomInset,
  });

  final Conversation chat;

  final Offset start;

  /// Whether it left its place, so that the others may close the gap.
  bool away = false;

  /// From the finger to the middle of the circle.
  final Offset grip;
  final double keyboard;

  /// The keyboard or the navigation bar.
  final double bottomInset;
  bool onTarget = false;

  /// Where the chat goes after it was let go away from the X.
  Offset? home;
  bool removed = false;
}

/// Fills the width it is given and is [height] tall. The X for removing chats
/// draws itself over the whole screen while a chat is dragged.
class AssistantChatRow extends StatefulWidget {
  const new({
    required this.chat,
    required this.shelf,
    required this.bubble,
    required this.bubbleLanded,
    required this.place,
    required this.onNewChat,
    required this.onOpenChat,
    required this.onOpenAll,
    super.key,
  });

  static const height = 62.0;

  final ChatController chat;
  final ChatShelf shelf;

  /// Apollo's living bubble, drawn on the button for a new chat.
  final Widget bubble;

  /// Whether [bubble] is in its place, and not still on its way there.
  final bool bubbleLanded;
  final AssistantPlace place;
  final VoidCallback onNewChat;
  final ValueChanged<String> onOpenChat;
  final VoidCallback onOpenAll;

  @override
  State<AssistantChatRow> createState() => _AssistantChatRowState();
}

class _AssistantChatRowState extends State<AssistantChatRow>
    with TickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 220);

  final _overlay = OverlayPortalController();
  final ValueNotifier<Offset> _center = ValueNotifier(Offset.zero);
  late final _reveal = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 150),
  );
  late final _pull = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 130),
  );
  late final _settle = AnimationController(vsync: this, duration: _duration)
    ..addStatusListener((status) {
      if (status.isCompleted) _finishDrag();
    });
  _Drag? _drag;
  bool _hadChats = false;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  String? get _openId => widget.place == AssistantPlace.chat
      ? widget.chat.activeConversationId
      : null;

  @override
  void initState() {
    super.initState();
    widget.shelf.reset();
  }

  @override
  void dispose() {
    _center.dispose();
    _reveal.dispose();
    _pull.dispose();
    _settle.dispose();
    super.dispose();
  }

  void _animate(AnimationController controller, double target) {
    if (_still) {
      controller.value = target;
    } else {
      controller.animateTo(target);
    }
  }

  Offset _slotCenter(int index) {
    final row = context.findRenderObject()! as RenderBox;
    return _inOverlay(
      row.localToGlobal(
        Offset(
          _edge + _pitch * (index + 1) + AssistantRowCircle.size / 2,
          AssistantChatRow.height / 2,
        ),
      ),
    );
  }

  RenderBox get _overlayBox =>
      Overlay.of(context).context.findRenderObject()! as RenderBox;

  Offset _inOverlay(Offset global) => _overlayBox.globalToLocal(global);

  Offset _targetCenter(_Drag drag) {
    final size = _overlayBox.size;
    return Offset(
      size.width / 2,
      size.height - drag.bottomInset - _targetMargin - _targetSize / 2,
    );
  }

  void _lift(Conversation chat, int index, Offset finger) {
    if (_drag != null) return;
    final view = View.of(context);
    final center = _slotCenter(index);
    _center.value = center;
    _pull.value = 0;
    _settle.value = 0;
    HapticFeedback.mediumImpact().ignore();
    setState(() {
      _drag = _Drag(
        chat: chat,
        start: center,
        grip: center - _inOverlay(finger),
        keyboard: view.viewInsets.bottom / view.devicePixelRatio,
        bottomInset:
            math.max(view.viewInsets.bottom, view.viewPadding.bottom) /
            view.devicePixelRatio,
      );
    });
    _overlay.show();
    _animate(_reveal, 1);
  }

  void _move(Conversation chat, Offset finger) {
    final drag = _held(chat);
    if (drag == null) return;
    _center.value = _inOverlay(finger) + drag.grip;
    if (!drag.away &&
        (_center.value - drag.start).distance > AssistantRowCircle.size / 2) {
      setState(() => drag.away = true);
    }
    final distance = (_center.value - _targetCenter(drag)).distance;
    final onTarget =
        distance <= (drag.onTarget ? _releaseRadius : _captureRadius);
    if (onTarget == drag.onTarget) return;
    drag.onTarget = onTarget;
    if (onTarget) HapticFeedback.mediumImpact().ignore();
    _animate(_pull, onTarget ? 1 : 0);
  }

  void _drop(Conversation chat, List<Conversation> shown) {
    final drag = _held(chat);
    if (drag == null) return;
    final index = shown.indexWhere((other) => other.id == chat.id);
    setState(() {
      if (drag.onTarget || index < 0) {
        drag.removed = true;
      } else {
        drag.home = _slotCenter(index);
      }
    });
    if (drag.onTarget) _remove(chat);
    _animate(_reveal, 0);
    _animate(_settle, 1);
  }

  _Drag? _held(Conversation chat) {
    final drag = _drag;
    if (drag == null || drag.removed || drag.home != null) return null;
    return drag.chat.id == chat.id ? drag : null;
  }

  void _finishDrag() {
    _overlay.hide();
    setState(() => _drag = null);
  }

  void _remove(Conversation chat) {
    final open = chat.id == _openId;
    setState(() => widget.shelf.remove(chat));
    if (open) widget.onNewChat();
  }

  bool _isWorking(String id) =>
      widget.chat.isConversationWorking(id) &&
      !(widget.chat.activePromptFor(id)?.kind.isTurnBound ?? false);

  @override
  Widget build(BuildContext context) => OverlayPortal(
    controller: _overlay,
    overlayChildBuilder: _buildDragLayer,
    child: SizedBox(
      height: AssistantChatRow.height,
      child: LayoutBuilder(
        builder: (context, constraints) => ListenableBuilder(
          listenable: widget.chat.conversationListChanges,
          builder: (context, _) => _buildRow(context, constraints.maxWidth),
        ),
      ),
    ),
  );

  Widget _buildRow(BuildContext context, double width) {
    final chat = widget.chat;
    final colors = context.apolloColors;
    final fitting = (width - 2 * _edge + 9) ~/ _pitch;
    final capacity = math.max(0, fitting - 2);
    final arranged = widget.shelf.arrange(
      chat.conversations,
      openId: _openId,
      capacity: capacity,
    );
    final shown = arranged.take(capacity).toList();
    final shownIds = {for (final chat in shown) chat.id};
    final dragged = _drag;
    final lifted = dragged != null && dragged.away && dragged.home == null
        ? dragged.chat.id
        : null;

    // The next chat waits unseen, so that chats fade in and out at the end.
    final placed = [
      for (final chat in arranged.take(capacity + 1))
        if (chat.id != lifted) chat,
    ];
    final appear = _hadChats;
    _hadChats |= arranged.isNotEmpty;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        for (final (index, conversation) in placed.indexed)
          _buildChat(
            conversation,
            index,
            shown: shown,
            visible: shownIds.contains(conversation.id),
            appear: appear,
          ),
        if (lifted != null)
          _buildChat(
            dragged!.chat,
            math.max(0, shown.indexWhere((chat) => chat.id == lifted)),
            shown: shown,
            visible: false,
            appear: false,
          ),
        Positioned(
          right: _edge,
          top: (AssistantChatRow.height - AssistantRowCircle.size) / 2,
          child: _buildAllChats(
            colors,
            hasNews:
                chat.inboxCards.any((card) => !card.isRead) ||
                chat.conversations.any(
                  (other) =>
                      !shownIds.contains(other.id) &&
                      chat.isConversationUnread(other.id),
                ),
          ),
        ),
        Positioned(
          left: _edge,
          top: (AssistantChatRow.height - AssistantRowCircle.size) / 2,
          child: AssistantRowCircle(
            label: 'New chat',
            selected:
                widget.place == AssistantPlace.chat &&
                chat.activeConversationId == null &&
                chat.activeInboxCard == null,
            outlined: widget.bubbleLanded,
            onTap: widget.onNewChat,
            child: IgnorePointer(child: ExcludeSemantics(child: widget.bubble)),
          ),
        ),
      ],
    );
  }

  Widget _buildAllChats(ApolloColors colors, {required bool hasNews}) =>
      AssistantRowCircle(
        label: hasNews ? 'All chats, something new' : 'All chats',
        selected: widget.place != AssistantPlace.chat,
        hasNews: hasNews,
        onTap: widget.onOpenAll,
        child: AssistantRowFace(
          color: colors.bg,
          child: Icon(Icons.notes_rounded, size: 24, color: colors.ink),
        ),
      );

  Widget _buildChat(
    Conversation conversation,
    int index, {
    required List<Conversation> shown,
    required bool visible,
    required bool appear,
  }) {
    final id = conversation.id;
    final selected = id == _openId;
    final working = _isWorking(id);
    final hasNews = !selected && widget.chat.isConversationUnread(id);
    final title = resolveConversationDisplayTitle(conversation);
    final held = _drag?.chat.id == id;
    final duration = _still ? Duration.zero : _duration;
    return AnimatedPositioned(
      key: ValueKey('assistant-row-$id'),
      duration: duration,
      curve: Curves.easeOutCubic,
      left: _edge + _pitch * (index + 1),
      top: (AssistantChatRow.height - AssistantRowCircle.size) / 2,
      child: TweenAnimationBuilder(
        tween: Tween<double>(
          begin: appear ? 0 : null,
          end: visible || held ? 1 : 0,
        ),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, shownness, child) => Opacity(
          opacity: held ? 0 : shownness,
          child: Transform.scale(
            scale: lerpDouble(0.6, 1, shownness),
            child: child,
          ),
        ),
        child: IgnorePointer(
          ignoring: !visible,
          child: ExcludeSemantics(
            excluding: !visible,
            child: Listener(
              onPointerCancel: (_) => _drop(conversation, shown),
              child: GestureDetector(
                excludeFromSemantics: true,
                onLongPressStart: (details) =>
                    _lift(conversation, index, details.globalPosition),
                onLongPressMoveUpdate: (details) =>
                    _move(conversation, details.globalPosition),
                onLongPressEnd: (_) => _drop(conversation, shown),
                child: AssistantRowCircle(
                  label: [
                    title,
                    if (working) 'working',
                    if (hasNews) 'new reply',
                  ].join(', '),
                  selected: selected,
                  working: working,
                  hasNews: hasNews,
                  onTap: () => widget.onOpenChat(id),
                  onRemove: () => _remove(conversation),
                  child: AssistantRowFace(
                    child: ConversationAvatar(
                      conversation: conversation,
                      diameter: AssistantRowCircle.size,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDragLayer(BuildContext context) {
    final drag = _drag;
    if (drag == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ListenableBuilder(
          listenable: Listenable.merge([_center, _reveal, _pull, _settle]),
          builder: (context, face) => _buildDrag(drag, face!),
          child: AssistantRowFace(
            child: ConversationAvatar(
              conversation: drag.chat,
              diameter: AssistantRowCircle.size,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildDrag(_Drag drag, Widget face) {
    final target = _targetCenter(drag);
    final reveal = Curves.easeOut.transform(_reveal.value);
    final pull = Curves.easeOut.transform(_pull.value);
    final settle = Curves.easeOutCubic.transform(_settle.value);
    final held = Offset.lerp(_center.value, target, pull)!;
    return Stack(
      children: [
        Positioned.fill(
          bottom: drag.keyboard,
          child: Opacity(
            opacity: reveal,
            child: const DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  stops: [0.6, 1],
                  colors: [Color(0x0017102A), Color(0x8017102A)],
                ),
              ),
            ),
          ),
        ),
        _centered(
          target,
          _targetSize,
          Opacity(
            opacity: reveal,
            child: Transform.scale(
              scale: lerpDouble(0.6, 1, reveal)! + 0.1 * pull,
              child: _DropTarget(hit: pull),
            ),
          ),
        ),
        _centered(
          Offset.lerp(held, drag.home ?? held, settle)!,
          AssistantRowCircle.size,
          Transform.rotate(
            angle: -7 * math.pi / 180 * reveal * (1 - pull),
            child: Transform.scale(
              scale: drag.removed ? 1 - settle : 1 + 0.08 * reveal,
              child: face,
            ),
          ),
        ),
      ],
    );
  }

  Widget _centered(Offset center, double size, Widget child) => Positioned(
    left: center.dx - size / 2,
    top: center.dy - size / 2,
    width: size,
    height: size,
    child: child,
  );
}

/// The X that takes a chat out of the row, like the one of the chat bubbles.
class _DropTarget extends StatelessWidget {
  const new({required this.hit});

  final double hit;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    key: const ValueKey('assistant-row-remove'),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: Color.lerp(const Color(0xE01E1E2E), ApolloColors.mocha.alert, hit),
      border: Border.all(color: Colors.white, width: 2),
    ),
    child: const Icon(Icons.close_rounded, size: 34, color: Colors.white),
  );
}

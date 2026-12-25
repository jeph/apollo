import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const double _edge = 4;
const double _gap = 9;
const double _pitch = AssistantRowCircle.size + _gap;

/// Where the chats start and end, just beside the two buttons.
const double _chatsInset = _edge + AssistantRowCircle.size + 2;
const double _lead = _gap - 2;
const double _fadeWidth = 14;

/// Keeps the edge of the fade's mask off the chats. Between two pixels it hides
/// only a part of what is there, which would show as a thin line.
const double _maskMargin = 1;
const double _shadow = 12;

/// How much of the next chat is in sight beside the open one.
const double _peek = 20;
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
    required this.openIds,
    required this.bubble,
    required this.bubbleLanded,
    required this.place,
    required this.onNewChat,
    required this.onOpenChat,
    required this.onCloseChat,
    required this.onOpenAll,
    required this.onClose,
    super.key,
  });

  static const height = 62.0;

  final ChatController chat;
  final Iterable<String> openIds;

  /// Apollo's living bubble, drawn on the button for a new chat.
  final Widget bubble;

  /// Whether [bubble] is in its place, and not still on its way there.
  final bool bubbleLanded;
  final AssistantPlace place;
  final VoidCallback onNewChat;
  final ValueChanged<String> onOpenChat;
  final ValueChanged<String> onCloseChat;
  final VoidCallback onOpenAll;

  /// Closes the assistant, which a second tap on either button and one on an
  /// empty spot do.
  final VoidCallback onClose;

  @override
  State<AssistantChatRow> createState() => _AssistantChatRowState();
}

class _AssistantChatRowState extends State<AssistantChatRow>
    with TickerProviderStateMixin {
  static const Duration _duration = Duration(milliseconds: 220);

  final _overlay = OverlayPortalController();
  final _scroll = ScrollController();
  final ValueNotifier<Offset> _center = ValueNotifier(Offset.zero);
  late final _targetShown = AnimationController(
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
  bool _wereChatsShown = false;
  double _chatsWidth = 0;
  ({int index, double width})? _revealed;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  String? get _openId => widget.place == AssistantPlace.chat
      ? widget.chat.activeConversationId
      : null;

  @override
  void dispose() {
    _scroll.dispose();
    _center.dispose();
    _targetShown.dispose();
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
          _chatsInset +
              _lead +
              _pitch * index +
              AssistantRowCircle.size / 2 -
              _scroll.offset,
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
    _animate(_targetShown, 1);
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
    if (drag.onTarget) widget.onCloseChat(chat.id);
    _animate(_targetShown, 0);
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

  bool _isWorking(String id) =>
      widget.chat.isConversationWorking(id) &&
      widget.chat.waitingPromptFor(id) == null;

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
    final ids = widget.openIds.toSet();
    final byId = {
      for (final other in chat.conversations)
        if (ids.contains(other.id)) other.id: other,
    };
    final shown = [for (final id in ids) ?byId[id]];
    final revealedId = _openId ?? _idAtStart(shown);
    _reveal(shown.indexWhere((chat) => chat.id == revealedId), width);
    _wereChatsShown |= shown.isNotEmpty;
    const top = (AssistantChatRow.height - AssistantRowCircle.size) / 2;

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned(
          left: _chatsInset - _maskMargin,
          right: _chatsInset - _maskMargin,
          top: 0,
          bottom: -_shadow,
          // Scrolling needs the whole width, but a tap between or beside the
          // chats is one outside the assistant.
          child: GestureDetector(
            excludeFromSemantics: true,
            onTap: widget.onClose,
            child: _buildChats(shown),
          ),
        ),
        Positioned(
          right: _edge,
          top: top,
          child: _buildAllChats(
            colors,
            hasNews:
                chat.inboxCards.any((card) => !card.isRead) ||
                chat.conversations.any(
                  (other) =>
                      !byId.containsKey(other.id) &&
                      chat.isConversationUnread(other.id),
                ),
          ),
        ),
        Positioned(left: _edge, top: top, child: _buildNewChat()),
      ],
    );
  }

  /// Chats keep their places, so one with news can be out of sight. The row
  /// only starts there and doesn't move under the user's finger later.
  String? _idAtStart(List<Conversation> shown) {
    if (_wereChatsShown) return null;
    final ids = {for (final chat in shown) chat.id};
    return widget.chat.conversations
        .where((chat) => ids.contains(chat.id))
        .where((chat) => widget.chat.isConversationUnread(chat.id))
        .firstOrNull
        ?.id;
  }

  /// Scrolls to a chat, and a bit further to show that there are more.
  void _reveal(int index, double width) {
    final target = index < 0 ? null : (index: index, width: width);
    if (target == _revealed) return;
    final wasHidden = _revealed == null;
    _revealed = target;
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = _scroll.position;
      final start = _pitch * index - _peek;
      final end =
          _lead + _pitch * (index + 1) + _peek - position.viewportDimension;
      final offset = position.pixels
          .clamp(math.min(start, end), math.max(start, end))
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      if (offset == position.pixels) return;
      if (_still || wasHidden) {
        position.jumpTo(offset);
      } else {
        position
            .animateTo(offset, duration: _duration, curve: Curves.easeOutCubic)
            .ignore();
      }
    });
  }

  Widget _buildChats(List<Conversation> shown) {
    final dragged = _drag;
    final heldId = dragged != null && !dragged.removed ? dragged.chat.id : null;
    final lifted = dragged != null && dragged.away && dragged.home == null
        ? shown.indexWhere((chat) => chat.id == heldId)
        : -1;
    // A gesture needs its circle, also when the chat is deleted meanwhile.
    final placed = [
      ...shown,
      if (heldId != null && shown.every((chat) => chat.id != heldId))
        dragged!.chat,
    ];
    final appear = _hadChats;
    _hadChats |= shown.isNotEmpty;
    final width = _lead + _pitch * shown.length;
    final shrinks = width < _chatsWidth;
    _chatsWidth = width;

    return ListenableBuilder(
      listenable: _scroll,
      builder: (context, child) => ShaderMask(
        blendMode: BlendMode.dstIn,
        shaderCallback: _fade,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: _maskMargin),
          child: child,
        ),
      ),
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context)
            .copyWith(overscroll: false, scrollbars: false),
        child: SingleChildScrollView(
          controller: _scroll,
          scrollDirection: Axis.horizontal,
          child: AnimatedContainer(
            duration: shrinks && !_still ? _duration : Duration.zero,
            curve: Curves.easeOutCubic,
            width: width,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                for (final (index, conversation) in placed.indexed)
                  _buildChat(
                    conversation,
                    lifted >= 0 && lifted < index ? index - 1 : index,
                    shown: shown,
                    appear: appear,
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Lets the circles fade where more of them are out of sight.
  Shader _fade(Rect bounds) {
    final position = _scroll.position;
    final before = position.pixels;
    final after = position.maxScrollExtent - before;
    Color edge(double hidden) => Colors.white.withValues(
      alpha: 1 - (hidden / _fadeWidth).clamp(0, 1).toDouble(),
    );
    final start = _maskMargin / bounds.width;
    final end = (_maskMargin + _fadeWidth) / bounds.width;
    return LinearGradient(
      colors: [edge(before), Colors.white, Colors.white, edge(after)],
      stops: [start, end, 1 - end, 1 - start],
    ).createShader(bounds);
  }

  Widget _buildNewChat() {
    final isOpen =
        widget.place == AssistantPlace.chat &&
        widget.chat.activeConversationId == null &&
        widget.chat.activeInboxCard == null;
    return AssistantRowCircle(
      label: 'New chat',
      tapHint: isOpen ? 'close the assistant' : null,
      selected: isOpen,
      outlined: widget.bubbleLanded,
      onTap: isOpen ? widget.onClose : widget.onNewChat,
      child: IgnorePointer(child: ExcludeSemantics(child: widget.bubble)),
    );
  }

  Widget _buildAllChats(ApolloColors colors, {required bool hasNews}) {
    final isOpen = widget.place == AssistantPlace.allChats;
    return AssistantRowCircle(
      label: hasNews ? 'All chats, something new' : 'All chats',
      tapHint: isOpen ? 'close the assistant' : null,
      selected: widget.place != AssistantPlace.chat,
      hasNews: hasNews,
      onTap: isOpen ? widget.onClose : widget.onOpenAll,
      child: AssistantRowFace(
        color: colors.bg,
        child: Icon(Icons.notes_rounded, size: 24, color: colors.ink),
      ),
    );
  }

  Widget _buildChat(
    Conversation conversation,
    int index, {
    required List<Conversation> shown,
    required bool appear,
  }) {
    final id = conversation.id;
    final selected = id == _openId;
    final working = _isWorking(id);
    final hasNews = !selected && widget.chat.isConversationUnread(id);
    final held = _drag?.chat.id == id;
    final duration = _still ? Duration.zero : _duration;
    return AnimatedPositioned(
      key: ValueKey('assistant-row-$id'),
      duration: duration,
      curve: Curves.easeOutCubic,
      left: _lead + _pitch * index,
      top: (AssistantChatRow.height - AssistantRowCircle.size) / 2,
      child: TweenAnimationBuilder(
        tween: Tween<double>(begin: appear ? 0 : null, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, shownness, child) => Opacity(
          opacity: held ? 0 : shownness,
          child: Transform.scale(
            scale: lerpDouble(0.6, 1, shownness),
            child: child,
          ),
        ),
        child: Listener(
          onPointerCancel: (_) => _drop(conversation, shown),
          child: GestureDetector(
            excludeFromSemantics: true,
            dragStartBehavior: DragStartBehavior.down,
            onVerticalDragStart: (details) =>
                _lift(conversation, index, details.globalPosition),
            onVerticalDragUpdate: (details) =>
                _move(conversation, details.globalPosition),
            onVerticalDragEnd: (_) => _drop(conversation, shown),
            onLongPressStart: (details) =>
                _lift(conversation, index, details.globalPosition),
            onLongPressMoveUpdate: (details) =>
                _move(conversation, details.globalPosition),
            onLongPressEnd: (_) => _drop(conversation, shown),
            child: AssistantRowCircle(
              label: [
                resolveConversationDisplayTitle(conversation),
                if (working) 'working',
                if (hasNews) 'new reply',
              ].join(', '),
              selected: selected,
              working: working,
              hasNews: hasNews,
              onTap: () => widget.onOpenChat(id),
              onRemove: () => widget.onCloseChat(id),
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
    );
  }

  Widget _buildDragLayer(BuildContext context) {
    final drag = _drag;
    if (drag == null) return const SizedBox.shrink();
    return IgnorePointer(
      child: ExcludeSemantics(
        child: ListenableBuilder(
          listenable: Listenable.merge([_center, _targetShown, _pull, _settle]),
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
    final reveal = Curves.easeOut.transform(_targetShown.value);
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

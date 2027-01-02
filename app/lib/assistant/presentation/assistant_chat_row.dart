import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_call_button.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/pointers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const double _edge = 4;
const double _gap = 9;
const double _pitch = AssistantRowCircle.size + _gap;

/// How much of the next circle is in sight beside the selected one.
const double _peek = 20;
const double _targetSize = 72;
const double _targetMargin = 18;
const double _captureRadius = 54;
const double _releaseRadius = 68;

const Key _newChatKey = ValueKey('assistant-row-new');
const Key _allChatsKey = ValueKey('assistant-row-all');
const _dismissLabel = 'Dismiss the assistant';

/// A circle that can be dragged onto the X.
typedef _Circle = ({
  Key key,

  /// Null once its chat was deleted.
  int? slot,

  /// Null for the bubble and All chats.
  Conversation? chat,
  Widget face,
  VoidCallback onRemove,
});

/// What the row shows of a call instead of the chats.
typedef AssistantCallRow = ({
  String label,

  /// The bubble stays on the side of the screen where it was.
  bool isBubbleOnRight,

  /// The first one gets closest to the bubble.
  List<Widget> buttons,

  /// Gets the place at the other end of the row.
  Widget hangUp,
});

final class _Drag({
  required final _Circle circle,
  required final Offset start,

  /// From the pointer to the middle of the circle.
  required final Offset grip,
  required final double keyboard,

  /// The keyboard, or what the system shows at the lower edge.
  required final double bottomInset,
}) {
  /// Whether it left its place, so that the others may close the gap.
  bool away = false;

  bool onTarget = false;

  /// Where the circle goes after it was let go away from the X.
  Offset? home;
  bool removed = false;
}

/// Fills the width it is given and is [height] tall. Its circles line up at the
/// right, and scroll once they don't fit. The X that takes chats out of the row
/// or dismisses the assistant draws itself over the whole screen during a drag.
class const AssistantChatRow({
  required final ChatController chat,
  required final Iterable<String> openIds,

  /// Apollo's living bubble, drawn on the button for a new chat.
  required final Widget bubble,

  /// Stands in for [bubble] under the user's pointer.
  required final Widget draggedBubble,

  /// Whether [bubble] is in its place, and not still on its way there.
  required final bool bubbleLanded,
  required final AssistantPlace place,

  /// Null while no call goes along with the card.
  required final AssistantCallRow? call,

  /// The space before the first and after the last circle, which scrolls too.
  required final double margin,
  required final VoidCallback onTouchBubble,
  required final VoidCallback onNewChat,
  required final ValueChanged<String> onOpenChat,
  required final ValueChanged<String> onCloseChat,
  required final VoidCallback onOpenAll,

  /// Closes the assistant, which a tap on whatever is open and one on an empty
  /// spot do.
  required final VoidCallback onClose,

  /// Closes the assistant without leaving its bubble on the screen, which
  /// dropping the bubble or All chats on the X does.
  required final VoidCallback onDismiss,

  /// Whether the view is the whole screen, and not a see-through window.
  final bool fillsScreen = true,

  /// Whether the sheet is on its way out, which ends a drag without a drop.
  final bool isLeaving = false,
  super.key,
}) extends StatefulWidget {
  static const height = 62.0;

  @override
  State<AssistantChatRow> createState() => _AssistantChatRowState();
}

class _AssistantChatRowState()
    extends State<AssistantChatRow>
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
  bool _wereChatsShown = false;
  int _count = 0;
  double _viewport = 0;
  ({AssistantPlace place, String? openId, double width})? _revealed;

  bool get _still => MediaQuery.disableAnimationsOf(context);

  bool get _isNewChat =>
      widget.place == AssistantPlace.chat &&
      widget.chat.activeConversationId == null &&
      widget.chat.activeInboxCard == null;

  String? get _openId => widget.place == AssistantPlace.chat
      ? widget.chat.activeConversationId
      : null;

  @override
  void didUpdateWidget(AssistantChatRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.isLeaving || oldWidget.isLeaving) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _putBack();
    });
  }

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

  double _widthOf(int count) =>
      2 * (widget.margin + _edge) +
      _pitch * (count + 1) +
      AssistantRowCircle.size;

  /// Where a circle is in a row of [count] chats. The bubble has the first
  /// slot, then come the chats and All chats.
  double _slotLeft(int slot, int count) =>
      math.max(0, _viewport - _widthOf(count)) +
      widget.margin +
      _edge +
      _pitch * slot;

  double _callBubbleLeft(AssistantCallRow call) => call.isBubbleOnRight
      ? _viewport - widget.margin - _edge - AssistantRowCircle.size
      : widget.margin + _edge;

  double _circleLeft(int slot) => switch (widget.call) {
    final call? => _callBubbleLeft(call),
    null => _slotLeft(slot, _count) - _scroll.offset,
  };

  Offset _circleCenter(int slot) {
    final row = context.findRenderObject()! as RenderBox;
    return _inOverlay(
      row.localToGlobal(
        Offset(
          _circleLeft(slot) + AssistantRowCircle.size / 2,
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

  void _lift(_Circle circle, Offset pointer) {
    final slot = circle.slot;
    if (_drag != null || slot == null) return;
    final view = View.of(context);
    final keyboard = view.viewInsets.bottom / view.devicePixelRatio;
    final center = _circleCenter(slot);
    _center.value = center;
    _pull.value = 0;
    _settle.value = 0;
    HapticFeedback.mediumImpact().ignore();
    setState(() {
      _drag = _Drag(
        circle: circle,
        start: center,
        grip: center - _inOverlay(pointer),
        keyboard: keyboard,
        bottomInset: math.max(
          keyboard,
          MediaQuery.viewPaddingOf(Overlay.of(context).context).bottom,
        ),
      );
    });
    _overlay.show();
    _animate(_targetShown, 1);
  }

  void _move(_Circle circle, Offset pointer) {
    final drag = _held(circle);
    if (drag == null) return;
    _center.value = _inSight(_inOverlay(pointer) + drag.grip);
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

  /// A mouse can leave a window that ends before the screen does.
  Offset _inSight(Offset center) {
    if (widget.fillsScreen) return center;
    const radius = AssistantRowCircle.size / 2;
    final size = _overlayBox.size;
    return Offset(
      center.dx.clamp(radius, size.width - radius),
      center.dy.clamp(radius, size.height - radius),
    );
  }

  void _drop(_Circle circle) {
    final drag = _held(circle);
    if (drag == null) return;
    final slot = circle.slot;
    setState(() {
      if (drag.onTarget || slot == null) {
        drag.removed = true;
      } else {
        drag.home = _circleCenter(slot);
      }
    });
    if (drag.onTarget) circle.onRemove();
    _animate(_targetShown, 0);
    _animate(_settle, 1);
  }

  void _putBack() {
    final drag = _drag;
    if (drag == null) return;
    drag.onTarget = false;
    _animate(_pull, 0);
    _drop(drag.circle);
  }

  _Drag? _held(_Circle circle) {
    final drag = _drag;
    if (drag == null || drag.removed || drag.home != null) return null;
    return drag.circle.key == circle.key ? drag : null;
  }

  void _finishDrag() {
    _overlay.hide();
    setState(() => _drag = null);
  }

  /// Most mice can only scroll up and down.
  void _scrollWithWheel(PointerSignalEvent event) {
    if (!isDesktop || event is! PointerScrollEvent) return;
    final delta = event.scrollDelta.dy;
    final position = _scroll.position;
    if (delta == 0 || position.maxScrollExtent == 0) return;
    GestureBinding.instance.pointerSignalResolver.register(
      event,
      (_) => position.pointerScroll(delta),
    );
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
    final isInCall = widget.call != null;
    final shown = [
      if (!isInCall)
        for (final id in ids) ?byId[id],
    ];
    if (!isInCall) _reveal(shown, width);
    _wereChatsShown |= shown.isNotEmpty;

    // Scrolling needs the whole width, but a tap between or beside the circles
    // is one outside the assistant.
    return GestureDetector(
      excludeFromSemantics: true,
      onTap: widget.onClose,
      child: Listener(
        onPointerSignal: _scrollWithWheel,
        child: _buildCircles(
          shown,
          width,
          allChats: _buildAllChats(
            colors,
            slot: shown.length + 1,
            hasNews:
                chat.inboxCards.any((card) => !card.isRead) ||
                chat.conversations.any(
                  (other) =>
                      !byId.containsKey(other.id) &&
                      chat.isConversationUnread(other.id),
                ),
          ),
        ),
      ),
    );
  }

  /// Chats keep their places, so one with news can be out of sight. The row
  /// only starts there and doesn't move under the user's pointer later.
  String? _idAtStart(List<Conversation> shown) {
    if (_wereChatsShown || _openId != null) return null;
    final ids = {for (final chat in shown) chat.id};
    return widget.chat.conversations
        .where((chat) => ids.contains(chat.id))
        .where((chat) => widget.chat.isConversationUnread(chat.id))
        .firstOrNull
        ?.id;
  }

  int? _selectedSlot(List<Conversation> shown) {
    if (widget.place != AssistantPlace.chat) return shown.length + 1;
    if (_isNewChat) return 0;
    final index = shown.indexWhere((chat) => chat.id == _openId);
    return index < 0 ? null : index + 1;
  }

  /// Scrolls to the selected circle, and a bit further to show that there are
  /// more.
  void _reveal(List<Conversation> shown, double width) {
    final startId = _idAtStart(shown);
    final selected = _selectedSlot(shown);
    final target = selected == null
        ? null
        : (place: widget.place, openId: _openId, width: width);
    if (startId == null && target == _revealed) return;
    final jumps = startId != null || _revealed == null;
    _revealed = target;
    final slot = startId == null
        ? selected
        : shown.indexWhere((chat) => chat.id == startId) + 1;
    if (slot == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final position = _scroll.position;
      final left = _slotLeft(slot, shown.length);
      final start = left - _gap - _peek;
      final end = left + _pitch + _peek - position.viewportDimension;
      final offset = position.pixels
          .clamp(math.min(start, end), math.max(start, end))
          .clamp(0.0, position.maxScrollExtent)
          .toDouble();
      if (offset == position.pixels) return;
      if (_still || jumps) {
        position.jumpTo(offset);
      } else {
        position
            .animateTo(offset, duration: _duration, curve: Curves.easeOutCubic)
            .ignore();
      }
    });
  }

  Widget _buildCircles(
    List<Conversation> shown,
    double viewport, {
    required Widget allChats,
  }) {
    final call = widget.call;
    final dragged = _drag;
    final held = dragged != null && !dragged.removed
        ? dragged.circle.chat
        : null;
    final lifted = dragged != null && dragged.away && dragged.home == null
        ? shown.indexWhere((chat) => chat.id == held?.id)
        : -1;
    // A gesture needs its circle, also when the chat is deleted meanwhile.
    final placed = [
      ...shown,
      if (held != null && shown.every((chat) => chat.id != held.id)) held,
    ];
    final count = shown.length;
    final shrinks = count < _count;
    _count = count;
    final glides = widget.bubbleLanded && !_still && viewport == _viewport;
    _viewport = viewport;
    final duration = glides ? _duration : Duration.zero;
    final width = math.max(viewport, _widthOf(count));
    // The others close the gap as they will once the lifted chat is gone.
    final settled = lifted < 0 ? count : count - 1;
    const top = (AssistantChatRow.height - AssistantRowCircle.size) / 2;

    return ScrollConfiguration(
      behavior: ScrollConfiguration.of(context)
          .copyWith(overscroll: false, scrollbars: false),
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        // The bubble flies in from outside the row.
        clipBehavior: Clip.none,
        child: AnimatedContainer(
          duration: shrinks ? duration : Duration.zero,
          curve: Curves.easeOutCubic,
          width: width,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final (index, conversation) in placed.indexed)
                _buildChat(
                  conversation,
                  left: _slotLeft(
                    lifted >= 0 && lifted < index ? index : index + 1,
                    settled,
                  ),
                  shown: shown,
                  duration: duration,
                ),
              if (call == null)
                AnimatedPositioned(
                  key: _allChatsKey,
                  duration: duration,
                  curve: Curves.easeOutCubic,
                  left: width - widget.margin - _edge - AssistantRowCircle.size,
                  top: top,
                  child: allChats,
                )
              else
                ..._buildCallButtons(call),
              AnimatedPositioned(
                key: _newChatKey,
                duration: duration,
                curve: Curves.easeOutCubic,
                left: call == null
                    ? _slotLeft(0, settled)
                    : _callBubbleLeft(call),
                top: top,
                child: call == null ? _buildNewChat() : _buildCallBubble(call),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _buildCallButtons(AssistantCallRow call) {
    const size = AssistantCallButton.size;
    const top = (AssistantChatRow.height - size) / 2;
    final start = widget.margin + _edge;
    final nearest = start + _pitch;
    Widget place(double fromBubble, Widget button) => Positioned(
      key: button.key,
      left: call.isBubbleOnRight ? null : fromBubble,
      right: call.isBubbleOnRight ? fromBubble : null,
      top: top,
      child: button,
    );
    return [
      for (final (index, button) in call.buttons.indexed)
        place(nearest + index * (size + _gap), button),
      place(_viewport - start - size, call.hangUp),
    ];
  }

  Widget _buildCallBubble(AssistantCallRow call) => _buildBubble(
    AssistantRowCircle(
      label: call.label,
      tapHint: 'close the chat and go on talking',
      selected: true,
      outlined: widget.bubbleLanded,
      onTap: widget.onClose,
      removeLabel: 'Hang up and remove bubble',
      onRemove: widget.onDismiss,
      child: IgnorePointer(child: ExcludeSemantics(child: widget.bubble)),
    ),
  );

  Widget _buildBubble(Widget child) => Listener(
    onPointerDown: (_) => widget.onTouchBubble(),
    child: _buildDraggable((
      key: _newChatKey,
      slot: 0,
      chat: null,
      face: widget.draggedBubble,
      onRemove: widget.onDismiss,
    ), child),
  );

  Widget _buildNewChat() {
    final isOpen = _isNewChat;
    return _buildBubble(
      AssistantRowCircle(
        label: 'New chat',
        tapHint: isOpen ? 'close the assistant' : null,
        selected: isOpen,
        outlined: widget.bubbleLanded,
        onTap: isOpen ? widget.onClose : widget.onNewChat,
        removeLabel: _dismissLabel,
        onRemove: widget.onDismiss,
        child: IgnorePointer(child: ExcludeSemantics(child: widget.bubble)),
      ),
    );
  }

  Widget _buildAllChats(
    ApolloColors colors, {
    required int slot,
    required bool hasNews,
  }) {
    final isOpen = widget.place == AssistantPlace.allChats;
    final face = AssistantRowFace(
      color: colors.bg,
      child: Icon(Icons.notes_rounded, size: 24, color: colors.ink),
    );
    return _buildDraggable(
      (
        key: _allChatsKey,
        slot: slot,
        chat: null,
        face: face,
        onRemove: widget.onDismiss,
      ),
      AssistantRowCircle(
        label: hasNews ? 'All chats, something new' : 'All chats',
        tapHint: isOpen ? 'close the assistant' : null,
        selected: widget.place != AssistantPlace.chat,
        hasNews: hasNews,
        onTap: isOpen ? widget.onClose : widget.onOpenAll,
        removeLabel: _dismissLabel,
        onRemove: widget.onDismiss,
        child: face,
      ),
    );
  }

  Widget _buildDraggable(_Circle circle, Widget child) => Listener(
    onPointerCancel: (_) => _drop(circle),
    child: GestureDetector(
      excludeFromSemantics: true,
      supportedDevices: fingers,
      dragStartBehavior: DragStartBehavior.down,
      onVerticalDragStart: (details) => _lift(circle, details.globalPosition),
      onVerticalDragUpdate: (details) => _move(circle, details.globalPosition),
      onVerticalDragEnd: (_) => _drop(circle),
      onLongPressStart: (details) => _lift(circle, details.globalPosition),
      onLongPressMoveUpdate: (details) => _move(circle, details.globalPosition),
      onLongPressEnd: (_) => _drop(circle),
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          if (isDesktop)
            MouseDragRecognizer:
                GestureRecognizerFactoryWithHandlers<MouseDragRecognizer>(
                  MouseDragRecognizer.new,
                  (mouse) => mouse
                    ..dragStartBehavior = DragStartBehavior.down
                    ..onStart = ((details) =>
                        _lift(circle, details.globalPosition))
                    ..onUpdate = ((details) =>
                        _move(circle, details.globalPosition))
                    ..onEnd = ((_) => _drop(circle)),
                ),
        },
        child: Opacity(
          opacity: _drag?.circle.key == circle.key ? 0 : 1,
          child: child,
        ),
      ),
    ),
  );

  Widget _buildChat(
    Conversation conversation, {
    required double left,
    required List<Conversation> shown,
    required Duration duration,
  }) {
    final id = conversation.id;
    final selected = id == _openId;
    final working = _isWorking(id);
    final hasNews = !selected && widget.chat.isConversationUnread(id);
    final key = ValueKey('assistant-row-$id');
    final index = shown.indexWhere((other) => other.id == id);
    final face = AssistantRowFace(
      child: ConversationAvatar(
        conversation: conversation,
        diameter: AssistantRowCircle.size,
      ),
    );
    void remove() => widget.onCloseChat(id);
    return AnimatedPositioned(
      key: key,
      duration: duration,
      curve: Curves.easeOutCubic,
      left: left,
      top: (AssistantChatRow.height - AssistantRowCircle.size) / 2,
      child: TweenAnimationBuilder(
        tween: Tween<double>(begin: widget.bubbleLanded ? 0 : null, end: 1),
        duration: duration,
        curve: Curves.easeOutCubic,
        builder: (context, shownness, child) => Opacity(
          opacity: shownness,
          child: Transform.scale(
            scale: lerpDouble(0.6, 1, shownness),
            child: child,
          ),
        ),
        child: _buildDraggable(
          (
            key: key,
            slot: index < 0 ? null : index + 1,
            chat: conversation,
            face: face,
            onRemove: remove,
          ),
          AssistantRowCircle(
            label: [
              resolveConversationDisplayTitle(conversation),
              if (working) 'working',
              if (hasNews) 'new reply',
            ].join(', '),
            tapHint: selected ? 'close the assistant' : null,
            selected: selected,
            working: working,
            hasNews: hasNews,
            onTap: selected ? widget.onClose : () => widget.onOpenChat(id),
            removeLabel: 'Remove from row',
            onRemove: remove,
            child: face,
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
          child: drag.circle.face,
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
        if (widget.fillsScreen)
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

/// The X that circles are dropped on, like the one of the chat bubbles.
class const _DropTarget({required final double hit}) extends StatelessWidget {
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

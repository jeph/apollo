import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/data/bubble_path.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/call_side.dart';
import 'package:apollo/assistant/domain/sheet_place.dart';
import 'package:apollo/assistant/presentation/assistant_all_chats.dart';
import 'package:apollo/assistant/presentation/assistant_call_button.dart';
import 'package:apollo/assistant/presentation/assistant_card_content.dart';
import 'package:apollo/assistant/presentation/assistant_chat_row.dart';
import 'package:apollo/assistant/presentation/assistant_connection_notice.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/assistant/presentation/assistant_sheet_controls.dart';
import 'package:apollo/assistant/presentation/live_button.dart';
import 'package:apollo/assistant/presentation/living_bubble.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_shortcuts.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/chat/presentation/conversation_preview.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/smooth_height.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:apollo/shared/desktop.dart';
import 'package:apollo/shared/keyboard.dart';
import 'package:apollo/shared/pointers.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

class const AssistantSheet({
  required final AssistantController controller,
  required final VoidCallback onOpenApp,

  /// Where the sheet is in its view, whenever that changes.
  final ValueChanged<Rect>? onMoved,

  /// Slides the sheet out when it becomes true, and then calls [onLeft]. For a
  /// platform that doesn't do that itself.
  final bool isLeaving = false,
  final VoidCallback? onLeft,

  /// Null where the platform draws the bubble.
  final BubblePictures? bubble,

  /// Whether the view is the whole screen, and not a see-through window.
  final bool fillsScreen = true,
  super.key,
}) extends StatefulWidget {
  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState()
    extends State<AssistantSheet>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _rowGap = 5.0;
  static const _closingVelocity = 700.0;
  static const _closingPosition = 0.6;
  static const _drag = 0.135;
  static const _slide = Duration(milliseconds: 200);
  static const _minCardHeight = 120.0;
  static const _newChatHeight = 130.0;
  static const _maxControlsShare = 0.6;

  // How long the sheet waits for the keyboard, so that both move as one.
  static const _keyboardWait = Duration(milliseconds: 250);

  /// Flutter prepares no more frames than this before it has drawn the first.
  static const _framesAhead = 2;

  final GlobalKey _moving = GlobalKey();
  final GlobalKey _seat = GlobalKey();
  final GlobalKey _bubble = GlobalKey();
  final FocusNode _searchFocus = FocusNode();
  FocusNode _focus = FocusNode();
  late final _position = AnimationController(vsync: this);
  late final _flight = AnimationController(
    vsync: this,
    duration: BubblePath.time,
  )..addStatusListener((_) => setState(() {}));
  late ChatController _chat = _controller.chat;
  late ChatPage _page = _chat.page;
  late int _asked = _controller.asked;
  late AssistantPlace _place = _controller.place;
  late bool _introducing = _controller.isIntroducingLive;
  late bool _isInCall = _controller.isLiveChatOn;
  AssistantEntrance? _entrance;
  Timer? _waitingForKeyboard;
  double _keyboardBefore = 0;
  bool _typesWithoutLive = false;
  bool _reportsFlight = false;
  OrbPlace? _heldBubble;
  Rect? _area;
  bool _hasGivenBack = false;

  AssistantController get _controller => widget.controller;

  bool get _isNewChat =>
      _controller.place == AssistantPlace.chat && _controller.isNewChat;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
      ..addObserver(this)
      ..addPostFrameCallback(_reportPlaces);
    _controller.addListener(_followController);
    unawaited(_enter());
  }

  @override
  void didUpdateWidget(AssistantSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isLeaving && !oldWidget.isLeaving) unawaited(_leave());
  }

  Future<void> _leave() async {
    _stopWaiting();
    await _slideTo(0);
    widget.onLeft?.call();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_followController);
    _waitingForKeyboard?.cancel();
    _focus.dispose();
    _searchFocus.dispose();
    _position.dispose();
    _flight.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    if (_waitingForKeyboard == null || _keyboard == _keyboardBefore) return;
    _stopWaiting();
  }

  double get _keyboard => View.of(context).viewInsets.bottom;

  /// Whether the on-screen keyboard is about to come with the focus.
  bool get _bringsKeyboard => !_hasKeyboard && _keyboard == 0;

  /// With a keyboard of its own, typing covers nothing, so any chat is ready
  /// for it. A phone's volume buttons count as keys too.
  bool get _hasKeyboard =>
      isDesktop ||
      (isUsingKeyboard && PhysicalKeyboardScope.isConnected(context));

  Future<void> _enter() async {
    final entrance = await _controller.enter();
    if (!mounted) return;
    setState(() => _entrance = entrance);
    await WidgetsBinding.instance.endOfFrame;
    await _controller.takeOver();
    if (!mounted) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _flight.value = 1;
    } else {
      _flight.forward();
      _reportsFlight = _origin != null;
    }
    // Not earlier, because the keyboard would cover the waiting bubble.
    _typesWithoutLive = _isNewChat && (_controller.opensInLive || _introducing);
    final types =
        _isNewChat && !_typesWithoutLive ||
        _hasKeyboard && _controller.place == AssistantPlace.chat;
    if (types) _focus.requestFocus();
    if (types && _bringsKeyboard) {
      _waitForKeyboard();
    } else {
      _slideIn();
    }
  }

  void _waitForKeyboard() {
    _waitingForKeyboard?.cancel();
    _keyboardBefore = _keyboard;
    setState(() => _waitingForKeyboard = Timer(_keyboardWait, _stopWaiting));
  }

  void _stopWaiting() {
    _waitingForKeyboard?.cancel();
    setState(() => _waitingForKeyboard = null);
    if (_position.value == 0) _slideIn();
  }

  void _slideIn() {
    unawaited(_slideTo(1));
  }

  void _followController() {
    if (_heldBubble != _controller.heldBubble) _followHeldBubble();
    final switched = _chat != _controller.chat;
    final asked = _asked != _controller.asked;
    final wasTyping = _focus.hasFocus && _keyboard > 0;
    _chat = _controller.chat;
    final renewed = _page != _chat.page;
    _page = _chat.page;
    _asked = _controller.asked;
    final returned = _place != _controller.place;
    _place = _controller.place;
    final introduces = _controller.isIntroducingLive && !_introducing;
    _introducing = _controller.isIntroducingLive;
    if (_isInCall && !_controller.isLiveChatOn) _typesWithoutLive = false;
    _isInCall = _controller.isLiveChatOn;
    // A page brings its own text field.
    if (switched || (renewed && _hasKeyboard)) _replaceFocus();
    if (_isNewChat && (switched || _typesWithoutLive)) {
      _typesWithoutLive = _controller.opensInLive || _introducing;
      if (_typesWithoutLive) return;
      _focus.requestFocus();
      if (_bringsKeyboard) _waitForKeyboard();
    } else if (_hasKeyboard && _place == AssistantPlace.chat) {
      if (switched || renewed || returned) _takeKeyboard();
    } else if (switched ||
        asked ||
        introduces ||
        _controller.place != AssistantPlace.chat) {
      if (wasTyping) _waitForKeyboard();
      _focus.unfocus();
    }
  }

  /// With VoiceOver on, a Mac loses the keyboard with a text field that goes
  /// while it has it. So the search gives it up first.
  void _takeKeyboard() {
    if (!_searchFocus.hasFocus) return _focus.requestFocus();
    _searchFocus.unfocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  void _followHeldBubble() {
    final held = _controller.heldBubble;
    setState(() {
      _heldBubble = held;
      _hasGivenBack = false;
    });
    if (held != null) {
      unawaited(_giveBack(held));
    } else if (_controller.isOpen) {
      _slideIn();
    }
  }

  Future<void> _giveBack(OrbPlace held) async {
    // The platform draws its own bubble by the end of this frame.
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted || _heldBubble != held) return;
    setState(() => _hasGivenBack = true);
    for (var frame = 0; frame <= _framesAhead; frame++) {
      await WidgetsBinding.instance.endOfFrame;
    }
    if (!mounted || _heldBubble != held) return;
    await _controller.giveBack();
  }

  /// Gives the text field of another chat its own focus. It would not hear of a
  /// focus that was there before it.
  void _replaceFocus() {
    final previous = _focus;
    setState(() => _focus = FocusNode());
    WidgetsBinding.instance.addPostFrameCallback((_) => previous.dispose());
  }

  // Runs after every frame, because the sheet can move without a rebuild.
  void _reportPlaces(Duration _) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(_reportPlaces);
    _reportMove();
    if (_heldBubble != null) return;
    _controller.layout(reachesBottomEdge: !_floats, seat: _placeOf(_seat));
    if (_reportsFlight) _reportFlight();
  }

  void _reportMove() {
    final onMoved = widget.onMoved;
    final area = onMoved == null ? null : _areaOf(_moving);
    if (area == null || area == _area) return;
    onMoved!(_area = area);
  }

  void _reportFlight() {
    // A slow keyboard lets the sheet rise for longer than the bubble flies.
    _reportsFlight = _flight.isAnimating || _position.isAnimating;
    final place = _placeOf(_bubble);
    if (place == null) return;
    unawaited(_controller.showFlight(place, isLanded: !_reportsFlight));
  }

  /// In logical pixels.
  Rect? _areaOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    return box == null
        ? null
        : MatrixUtils.transformRect(
            box.getTransformTo(null),
            Offset.zero & box.size,
          );
  }

  OrbPlace? _placeOf(GlobalKey key) {
    final place = _areaOf(key);
    if (place == null) return null;
    final ratio = View.of(context).devicePixelRatio;
    return (
      centerX: place.center.dx * ratio,
      centerY: place.center.dy * ratio,
      diameter: place.width * ratio,
    );
  }

  bool get _floats =>
      MediaQuery.sizeOf(context).width >= ChatWorkspace.sidebarBreakpoint;

  bool get _bubbleLanded =>
      _flight.isCompleted || (_entrance != null && _origin == null);

  OrbPlace? get _origin {
    final from = _entrance?.from;
    if (from == null) return null;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return (
      centerX: from.centerX / ratio,
      centerY: from.centerY / ratio,
      diameter: from.diameter / ratio,
    );
  }

  double get _remainingSlide => _slideDistance * (1 - _position.value);

  // All the way down, below the edge of the screen.
  double get _slideDistance =>
      _moving.currentContext!.size!.height + _spaceBelow(context);

  static double _spaceBelow(BuildContext context) =>
      MediaQuery.viewPaddingOf(context).bottom + sheetMargin;

  TickerFuture _slideTo(double position) => _position.animateTo(
    position,
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide,
    curve: Curves.easeOutCubic,
  );

  void _close() => unawaited(_controller.close());

  Map<ShortcutActivator, VoidCallback> _shortcuts() => chatShortcuts(
    search: _search,
    toggleList: () => _controller.showPlace(
      _controller.place == AssistantPlace.allChats
          ? AssistantPlace.chat
          : AssistantPlace.allChats,
    ),
    startChat: _controller.startNewChat,
    openInbox: _openInbox,
    openRecentChat: _openRecentChat,
    move: (step) => moveThroughChats(
      _controller.chat,
      step,
      isSearching: _controller.place == AssistantPlace.allChats,
      isInInbox: _controller.place == AssistantPlace.inbox,
      search: _search,
      openInbox: _openInbox,
      openRecentChat: _openRecentChat,
    ),
    openSettings: () => unawaited(_controller.openSettings()),
    goBack: () => _controller.place == AssistantPlace.chat
        ? _close()
        : _controller.showPlace(AssistantPlace.chat),
  );

  void _search() {
    _controller.showPlace(AssistantPlace.allChats);
    // The list may only come with the next frame.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        if (mounted) focusSearchField(_searchFocus);
      })
      ..ensureVisualUpdate();
  }

  void _openInbox() => _controller.showPlace(AssistantPlace.inbox);

  void _openRecentChat(int index) {
    final chat = _controller.chat.conversations.elementAtOrNull(index);
    if (chat != null) _controller.openConversation(chat.id);
  }

  void _dismiss() => unawaited(_controller.dismiss());

  void _reconnect() => unawaited(_controller.chat.reconnectNow());

  void _followDrag(DragUpdateDetails details) {
    _position.value -= details.delta.dy / _slideDistance;
  }

  void _endDrag(DragEndDetails details) {
    final velocity = details.velocity.pixelsPerSecond.dy;
    final closes =
        velocity > _closingVelocity ||
        (velocity > -_closingVelocity && _position.value < _closingPosition);
    if (closes) {
      final speed = velocity / _slideDistance;
      _position.animateWith(FrictionSimulation(_drag, _position.value, -speed));
      _close();
    } else {
      unawaited(_slideTo(1));
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final safe = media.viewPadding;
    final keyboard = media.viewInsets.bottom;
    final gap = _floats ? sheetMargin : 0.0;
    final behindSystemBar = _floats
        ? 0.0
        : math.max<double>(0, safe.bottom - keyboard);
    final bottom = math.max(keyboard, safe.bottom) + gap;
    final spaceBelow = _spaceBelow(context);
    final room = math.max<double>(0, media.size.height - bottom);
    final size = Size(
      media.size.width - safe.horizontal - 2 * gap,
      // A phone on its side only has room for it behind the status bar.
      math.max(room - safe.top - sheetMargin, math.min(room, _newChatHeight)),
    );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _close();
      },
      child: KeyboardShortcuts(
        bindings: widget.isLeaving ? const {} : _shortcuts(),
        child: Listener(
          onPointerDown: (_) => _controller.noteActivity(),
          onPointerUp: (_) => _controller.noteActivity(),
          child: ScaffoldMessenger(
            child: Stack(
              fit: StackFit.expand,
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  excludeFromSemantics: true,
                  onTap: _close,
                ),
                Positioned(
                  left: safe.left + gap,
                  right: safe.right + gap,
                  bottom: bottom - behindSystemBar,
                  child: AnimatedBuilder(
                    animation: _position,
                    builder: (_, child) => Transform.translate(
                      offset: Offset(0, spaceBelow * (1 - _position.value)),
                      child: FractionalTranslation(
                        translation: Offset(0, 1 - _position.value),
                        child: child,
                      ),
                    ),
                    child: MediaQuery(
                      data: media.copyWith(
                        size: size,
                        padding: EdgeInsets.zero,
                        viewInsets: EdgeInsets.zero,
                        viewPadding: EdgeInsets.zero,
                      ),
                      child: ListenableBuilder(
                        listenable: _controller,
                        builder: (_, _) => _buildSheet(
                          size,
                          behindSystemBar: behindSystemBar,
                          keyboardOpen: keyboard > 0,
                        ),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  left: safe.left,
                  right: safe.right,
                  top: safe.top,
                  bottom: bottom + AssistantSheetControls.height,
                  child: const _Notices(),
                ),
                if (_heldBubble case final place? when !_hasGivenBack)
                  HeldBubble(texture: _entrance?.bubble, place: place),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSheet(
    Size maxSize, {
    required double behindSystemBar,
    required bool keyboardOpen,
  }) {
    const rowHeight = AssistantChatRow.height + _rowGap;
    final showsRow = maxSize.height >= rowHeight + _minCardHeight;
    final cardHeight = maxSize.height - (showsRow ? rowHeight : 0);
    LivingBubble bubble(Widget? picture) => LivingBubble(
      texture: _heldBubble == null ? _entrance?.bubble : null,
      picture: picture,
      diameter: AssistantRowCircle.size,
    );
    return GestureDetector(
      key: _moving,
      excludeFromSemantics: true,
      supportedDevices: fingers,
      onVerticalDragUpdate: _followDrag,
      onVerticalDragEnd: _endDrag,
      child: RawGestureDetector(
        excludeFromSemantics: true,
        gestures: {
          if (isDesktop)
            MouseDragRecognizer:
                GestureRecognizerFactoryWithHandlers<MouseDragRecognizer>(
                  MouseDragRecognizer.new,
                  (mouse) => mouse
                    ..onUpdate = _followDrag
                    ..onEnd = _endDrag,
                ),
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (showsRow)
              Padding(
                padding: const EdgeInsets.only(bottom: _rowGap),
                child: AssistantChatRow(
                  chat: _controller.chat,
                  openIds: _controller.shelf.ids,
                  bubble: BubbleFlight(
                    key: _seat,
                    flight: _flight,
                    from: _origin,
                    slide: _position,
                    slideDistance: () => _remainingSlide,
                    child: KeyedSubtree(
                      key: _bubble,
                      child: bubble(widget.bubble?.lives),
                    ),
                  ),
                  draggedBubble: bubble(widget.bubble?.dragged),
                  bubbleLanded: _bubbleLanded,
                  place: _controller.place,
                  call: _controller.isLiveChatOn ? _callRow : null,
                  margin: _floats ? 0 : sheetMargin,
                  onTouchBubble: _controller.touchBubble,
                  onNewChat: _controller.startNewChat,
                  onOpenChat: _controller.openConversation,
                  onCloseChat: _controller.closeChat,
                  onOpenAll: () =>
                      _controller.showPlace(AssistantPlace.allChats),
                  onClose: _close,
                  onDismiss: _dismiss,
                  fillsScreen: widget.fillsScreen,
                  isLeaving: widget.isLeaving,
                ),
              ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: cardHeight + behindSystemBar,
              ),
              child: _buildCard(
                cardHeight,
                behindSystemBar: behindSystemBar,
                keyboardOpen: keyboardOpen,
              ),
            ),
          ],
        ),
      ),
    );
  }

  AssistantCallRow get _callRow {
    final from = _origin;
    final [chat, mute, hangUp] = callButtons(
      isChatOn: true,
      isMuted: _controller.isLiveMuted,
    );
    return (
      label: '${_controller.callKind.label} call',
      isBubbleOnRight:
          from == null || from.centerX > MediaQuery.widthOf(context) / 2,
      buttons: [
        AssistantCallButton(
          key: const ValueKey('call-chat'),
          button: chat,
          onTap: _controller.toggleLiveChat,
        ),
        AssistantCallButton(
          key: const ValueKey('call-mute'),
          button: mute,
          onTap: _controller.toggleLiveMute,
        ),
      ],
      hangUp: AssistantCallButton(
        key: const ValueKey('call-hang-up'),
        button: hangUp,
        onTap: _controller.hangUpLive,
      ),
    );
  }

  HeightHold? get _heightHold {
    if (_waitingForKeyboard != null) return HeightHold.keyboard;
    if (_controller.place != AssistantPlace.chat) return null;
    final chat = _controller.chat;
    if (chat.isLoadingMessages) return HeightHold.content;
    return chat.isFetchingMessages ? HeightHold.moreContent : null;
  }

  Widget _buildCard(
    double maxHeight, {
    required double behindSystemBar,
    required bool keyboardOpen,
  }) {
    const corner = Radius.circular(36);
    final radius = _floats
        ? const BorderRadius.all(corner)
        : const BorderRadius.vertical(top: corner);
    final chat = _controller.chat;
    final place = _controller.place;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: const [
          BoxShadow(
            color: Color(0x40161326),
            blurRadius: 34,
            offset: Offset(0, -4),
          ),
          BoxShadow(
            color: Color(0x3017152B),
            blurRadius: 6,
            offset: Offset(0, 2),
          ),
        ],
      ),
      child: Material(
        color: context.apolloColors.bg,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Flexible(
              child: AssistantCardContent(
                id: (chat, place),
                held: _heightHold,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _Header(
                      title: switch (place) {
                        AssistantPlace.chat => null,
                        AssistantPlace.allChats => 'All chats',
                        AssistantPlace.inbox => 'Inbox',
                      },
                      conversation: chat.activeConversation,
                      connection: chat.connectionSnapshot,
                      calls:
                          place == AssistantPlace.chat &&
                              !_introducing &&
                              !_controller.isLiveChatOn
                          ? _CallButtons(_controller)
                          : null,
                      onReconnect: _reconnect,
                      onOpenApp: widget.onOpenApp,
                    ),
                    Flexible(
                      child: place == AssistantPlace.chat
                          ? ConversationScreen.fromController(
                              controller: chat,
                              onOpenMenu: null,
                              onRespondToPrompt: _controller.respondToPrompt,
                              onRetryOutboxMessage:
                                  _controller.retryOutboxMessage,
                              onRetryFailedTurn: _controller.retryFailedTurn,
                              hugsMessages: true,
                              talk: _controller.talk,
                            )
                          : AssistantAllChats(
                              chat: chat,
                              place: place,
                              onOpenChat: _controller.openConversation,
                              onOpenCard: _controller.openInboxCard,
                              onOpenInbox: _openInbox,
                              onNewChat: _controller.startNewChat,
                              searchFocus: _searchFocus,
                            ),
                    ),
                  ],
                ),
              ),
            ),
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: math.min(
                  maxHeight,
                  math.max(
                    AssistantSheetControls.height,
                    _introducing || _controller.liveNotice != null
                        ? maxHeight - _minCardHeight
                        : maxHeight * _maxControlsShare,
                  ),
                ),
              ),
              child: AssistantSheetControls(
                controller: _controller,
                focus: _focus,
                keyboardOpen: keyboardOpen,
              ),
            ),
            SizedBox(height: behindSystemBar),
          ],
        ),
      ),
    );
  }
}

class const _CallButtons(final AssistantController controller)
    extends StatelessWidget {
  /// Everything beside the text of both buttons and the title.
  static const _fixedWidth = 200.0;

  /// Room for that text and the start of the title, in font sizes.
  static const _textWidth = 11;
  static const _fontSize = 14.0;

  @override
  Widget build(BuildContext context) {
    final fontSize = MediaQuery.textScalerOf(context).scale(_fontSize);
    final showsLabels =
        MediaQuery.widthOf(context) >= _fixedWidth + _textWidth * fontSize;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: showsLabels ? 8 : 0,
      children: [
        for (final kind in controller.callKinds)
          _button(kind, showsLabel: showsLabels),
      ],
    );
  }

  Widget _button(CallKind kind, {required bool showsLabel}) {
    final isAnyStarting = controller.isLiveStarting;
    final isStarting = isAnyStarting && controller.callKind == kind;
    return LiveButton(
      key: ValueKey('start-${kind.name}'),
      kind: kind,
      showsLabel: showsLabel,
      isStarting: isStarting,
      isBlocked: controller.isLiveBlocked(kind),
      onStart: isAnyStarting
          ? null
          : () => unawaited(controller.startLive(kind: kind)),
      onCancel: controller.hangUpLive,
    );
  }
}

class const _Header({
  /// Null for the title of the [conversation].
  required final String? title,
  required final Conversation? conversation,
  required final ChatConnectionSnapshot connection,

  /// Null where no call can start.
  required final Widget? calls,
  required final VoidCallback onReconnect,
  required final VoidCallback onOpenApp,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final style = ApolloTypography.barTitle(colors);
    final title = this.title;
    final conversation = this.conversation;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 12, 4),
      child: Row(
        children: [
          Expanded(
            child: AssistantConnectionNotice(
              snapshot: connection,
              onRetry: onReconnect,
              title: Semantics(
                header: true,
                child: title == null && conversation != null
                    ? ConversationPreview.title(conversation, style: style)
                    : Text(
                        title ?? 'New chat',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style,
                      ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          ?calls,
          ApolloRoundIconButton(
            tooltip: 'Open in Apollo',
            transparent: true,
            onPressed: onOpenApp,
            icon: Icon(Icons.open_in_full_rounded, color: colors.ink2),
          ),
        ],
      ),
    );
  }
}

/// Shows snack bars above the text field.
class const _Notices() extends StatelessWidget {
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: MediaQuery.removePadding(
      context: context,
      removeBottom: true,
      child: Theme(
        data: Theme.of(context).copyWith(
          snackBarTheme: const SnackBarThemeData(
            behavior: SnackBarBehavior.floating,
          ),
        ),
        child: const Scaffold(
          backgroundColor: Colors.transparent,
          resizeToAvoidBottomInset: false,
        ),
      ),
    ),
  );
}

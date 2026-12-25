import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_all_chats.dart';
import 'package:apollo/assistant/presentation/assistant_card_content.dart';
import 'package:apollo/assistant/presentation/assistant_chat_row.dart';
import 'package:apollo/assistant/presentation/assistant_connection_notice.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_row_circle.dart';
import 'package:apollo/assistant/presentation/assistant_sheet_controls.dart';
import 'package:apollo/assistant/presentation/living_bubble.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_workspace.dart';
import 'package:apollo/chat/presentation/conversation_preview.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/smooth_height.dart';
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

class AssistantSheet extends StatefulWidget {
  const new({required this.controller, required this.onOpenApp, super.key});

  final AssistantController controller;
  final VoidCallback onOpenApp;

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  static const _margin = 8.0;
  static const _rowGap = 5.0;
  static const _closingVelocity = 700.0;
  static const _closingPosition = 0.6;
  static const _drag = 0.135;
  static const _slide = Duration(milliseconds: 200);
  static const _flightTime = Duration(milliseconds: 350);
  static const _minCardHeight = 120.0;
  static const _maxControlsShare = 0.6;

  // How long the sheet waits for the keyboard, so that both move as one.
  static const _keyboardWait = Duration(milliseconds: 250);

  final GlobalKey _moving = GlobalKey();
  final GlobalKey _seat = GlobalKey();
  final GlobalKey _bubble = GlobalKey();
  final LayerLink _top = LayerLink();
  FocusNode _focus = FocusNode();
  late final _position = AnimationController(vsync: this);
  late final _flight = AnimationController(vsync: this, duration: _flightTime)
    ..addStatusListener((_) => setState(() {}));
  late ChatController _chat = _controller.chat;
  late int _asked = _controller.asked;
  late bool _introducing = _controller.isIntroducingLive;
  AssistantEntrance? _entrance;
  Timer? _waitingForKeyboard;
  double _keyboardBefore = 0;
  bool _typesWithoutLive = false;
  double _reportedSlide = 0;
  bool _reportsFlight = false;

  /// Where the bubble waits for Android once the user has let go of the sheet.
  double? _pinnedSlide;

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
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.removeListener(_followController);
    _waitingForKeyboard?.cancel();
    _focus.dispose();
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
    final types = _isNewChat && !_typesWithoutLive;
    if (types) _focus.requestFocus();
    if (types && _keyboard == 0) {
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
    if (_pinnedSlide != null && _controller.isOpen) {
      _pinnedSlide = null;
      _slideIn();
    }
    final switched = _chat != _controller.chat;
    final asked = _asked != _controller.asked;
    final wasTyping = _focus.hasFocus && _keyboard > 0;
    _chat = _controller.chat;
    _asked = _controller.asked;
    final introduces = _controller.isIntroducingLive && !_introducing;
    _introducing = _controller.isIntroducingLive;
    if (switched) _replaceFocus();
    if (_isNewChat && (switched || _typesWithoutLive)) {
      _typesWithoutLive = _controller.opensInLive || _introducing;
      if (_typesWithoutLive) return;
      _focus.requestFocus();
      if (_keyboard == 0) _waitForKeyboard();
    } else if (switched ||
        asked ||
        introduces ||
        _controller.place != AssistantPlace.chat) {
      if (wasTyping) _waitForKeyboard();
      _focus.unfocus();
    }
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
    if (_pinnedSlide != null) return;
    _reportedSlide = _remainingSlide;
    _controller.layout(coversNavigationBar: !_floats, seat: _placeOf(_seat));
    if (_reportsFlight) _reportFlight();
  }

  void _reportFlight() {
    // A slow keyboard lets the sheet rise for longer than the bubble flies.
    _reportsFlight = _flight.isAnimating || _position.isAnimating;
    final place = _placeOf(_bubble);
    if (place != null) unawaited(_controller.showFlight(place));
  }

  OrbPlace? _placeOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject() as RenderBox?;
    if (box == null) return null;
    final place = MatrixUtils.transformRect(
      box.getTransformTo(null),
      Offset.zero & box.size,
    );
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
      MediaQuery.viewPaddingOf(context).bottom + _margin;

  TickerFuture _slideTo(double position) => _position.animateTo(
    position,
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide,
    curve: Curves.easeOutCubic,
  );

  void _close() => unawaited(_controller.close());

  void _dismiss() => unawaited(_controller.dismiss());

  void _reconnect() => unawaited(_controller.chat.reconnectNow());

  void _followDrag(DragUpdateDetails details) {
    _position.value -= details.primaryDelta! / _slideDistance;
  }

  void _endDrag(DragEndDetails details) {
    final velocity = details.primaryVelocity!;
    final closes =
        velocity > _closingVelocity ||
        (velocity > -_closingVelocity && _position.value < _closingPosition);
    if (closes) {
      _pinnedSlide = _reportedSlide;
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
    final gap = _floats ? _margin : 0.0;
    final behindNavigationBar = _floats
        ? 0.0
        : math.max<double>(0, safe.bottom - keyboard);
    final bottom = math.max(keyboard, safe.bottom) + gap;
    final spaceBelow = _spaceBelow(context);
    final size = Size(
      media.size.width - safe.horizontal - 2 * gap,
      math.max(0, media.size.height - safe.top - _margin - bottom),
    );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (_, _) => _close(),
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
              bottom: bottom - behindNavigationBar,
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
                    builder: (_, _) => CompositedTransformTarget(
                      link: _top,
                      child: _buildSheet(
                        size,
                        behindNavigationBar: behindNavigationBar,
                        keyboardOpen: keyboard > 0,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Align(
              alignment: Alignment.topLeft,
              child: CompositedTransformFollower(
                link: _top,
                showWhenUnlinked: false,
                targetAnchor: Alignment.topCenter,
                followerAnchor: Alignment.bottomCenter,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: size.width),
                  child: FadeTransition(
                    // The sheet starts below the screen, but its top doesn't.
                    opacity: _position.drive(
                      CurveTween(curve: const Interval(0.7, 1)),
                    ),
                    child: ListenableBuilder(
                      listenable: _controller,
                      builder: (_, _) => _isNewChat
                          ? AssistantConnectionNotice(
                              snapshot: _controller.chat.connectionSnapshot,
                              onRetry: _reconnect,
                            )
                          : const SizedBox.shrink(),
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
          ],
        ),
      ),
    );
  }

  Widget _buildSheet(
    Size maxSize, {
    required double behindNavigationBar,
    required bool keyboardOpen,
  }) {
    const rowHeight = AssistantChatRow.height + _rowGap;
    final showsRow = maxSize.height >= rowHeight + _minCardHeight;
    final cardHeight = maxSize.height - (showsRow ? rowHeight : 0);
    final livingBubble = LivingBubble(
      texture: _entrance?.bubble,
      diameter: AssistantRowCircle.size,
    );
    return GestureDetector(
      key: _moving,
      excludeFromSemantics: true,
      onVerticalDragUpdate: _followDrag,
      onVerticalDragEnd: _endDrag,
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
                  pinnedAt: () => _pinnedSlide,
                  child: KeyedSubtree(key: _bubble, child: livingBubble),
                ),
                draggedBubble: livingBubble,
                bubbleLanded: _bubbleLanded,
                place: _controller.place,
                margin: _floats ? 0 : _margin,
                onNewChat: _controller.startNewChat,
                onOpenChat: _controller.openConversation,
                onCloseChat: _controller.closeChat,
                onOpenAll: () => _controller.showPlace(AssistantPlace.allChats),
                onClose: _close,
                onDismiss: _dismiss,
              ),
            ),
          ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: cardHeight + behindNavigationBar,
            ),
            child: _buildCard(
              cardHeight,
              behindNavigationBar: behindNavigationBar,
              keyboardOpen: keyboardOpen,
            ),
          ),
        ],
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
    required double behindNavigationBar,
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
                    if (!_isNewChat)
                      _Header(
                        title: switch (place) {
                          AssistantPlace.chat => null,
                          AssistantPlace.allChats => 'All chats',
                          AssistantPlace.inbox => 'Inbox',
                        },
                        conversation: chat.activeConversation,
                        connection: chat.connectionSnapshot,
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
                            )
                          : AssistantAllChats(
                              chat: chat,
                              place: place,
                              onOpenChat: _controller.openConversation,
                              onOpenCard: _controller.openInboxCard,
                              onOpenInbox: () =>
                                  _controller.showPlace(AssistantPlace.inbox),
                              onNewChat: _controller.startNewChat,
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
            SizedBox(height: behindNavigationBar),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const new({
    required this.title,
    required this.conversation,
    required this.connection,
    required this.onReconnect,
    required this.onOpenApp,
  });

  /// Null for the title of the [conversation].
  final String? title;
  final Conversation? conversation;
  final ChatConnectionSnapshot connection;
  final VoidCallback onReconnect;
  final VoidCallback onOpenApp;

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
class _Notices extends StatelessWidget {
  const new();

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

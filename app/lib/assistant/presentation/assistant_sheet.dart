import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/assistant_sheet_controls.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/conversation_preview.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/shared_content_destination_selector.dart';
import 'package:material_ui/material_ui.dart';

class AssistantSheet extends StatefulWidget {
  const new({required this.controller, required this.onOpenApp, super.key});

  final AssistantController controller;
  final VoidCallback onOpenApp;

  @override
  State<AssistantSheet> createState() => _AssistantSheetState();
}

class _AssistantSheetState extends State<AssistantSheet>
    with SingleTickerProviderStateMixin {
  static const _margin = 8.0;
  static const _maxWidth = 560.0;
  static const _maxHeightShare = 0.85;
  static const _closingVelocity = 700.0;
  static const _closingPosition = 0.6;
  static const _slide = Duration(milliseconds: 280);

  final GlobalKey _card = GlobalKey();
  final GlobalKey _seat = GlobalKey();
  final ResizeKeys _resizeKeys = (
    banner: GlobalKey(),
    thread: GlobalKey(),
    panel: GlobalKey(),
  );
  late final _position = AnimationController(vsync: this);
  bool _covered = false;

  AssistantController get _controller => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((time) {
      if (!mounted) return;
      unawaited(_slideTo(1));
      _reportSeat(time);
    });
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  // Runs after every frame, because the sheet can move without a rebuild.
  void _reportSeat(Duration _) {
    if (!mounted) return;
    WidgetsBinding.instance.addPostFrameCallback(_reportSeat);
    _controller.layout(
      dark: Theme.of(context).brightness == Brightness.dark,
      orb: _covered ? null : _seatPlace(),
    );
  }

  AssistantOrb? _seatPlace() {
    final seat = _seat.currentContext?.findRenderObject() as RenderBox?;
    if (seat == null) return null;
    final ratio = View.of(context).devicePixelRatio;
    final center = seat.localToGlobal(seat.size.center(Offset.zero)) * ratio;
    return (
      centerX: center.dx,
      centerY: center.dy,
      diameter: seat.size.width * ratio,
    );
  }

  TickerFuture _slideTo(double position) => _position.animateTo(
    position,
    duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : _slide,
    curve: Curves.easeOutCubic,
  );

  void _close() => unawaited(_controller.close());

  void _drag(DragUpdateDetails details) {
    _position.value -=
        details.primaryDelta! / _card.currentContext!.size!.height;
  }

  void _endDrag(DragEndDetails details) {
    final velocity = details.primaryVelocity!;
    final closes =
        velocity > _closingVelocity ||
        (velocity > -_closingVelocity && _position.value < _closingPosition);
    if (!closes) {
      unawaited(_slideTo(1));
      return;
    }
    unawaited(_slideTo(0).then((_) => _controller.close()));
  }

  Future<void> _chooseChat() async {
    final id = await pickConversation(
      context,
      _controller.chat,
      title: 'Chats',
    );
    if (id == null || !mounted) return;
    if (id.isEmpty) {
      _controller.startNewChat();
    } else {
      _controller.openConversation(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    _covered = ModalRoute.isCurrentOf(context) == false;
    final media = MediaQuery.of(context);
    final safe = media.viewPadding;
    final keyboard = media.viewInsets.bottom;
    final bottom = math.max(keyboard, safe.bottom) + _margin;
    final width = math.min(
      media.size.width - safe.horizontal - 2 * _margin,
      _maxWidth,
    );
    final height = math.max<double>(
      0,
      math.min(
        media.size.height * _maxHeightShare,
        media.size.height - safe.top - _margin - bottom,
      ),
    );
    return PopScope<void>(
      canPop: false,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _close();
      },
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
              left: safe.left + _margin,
              right: safe.right + _margin,
              bottom: bottom,
              child: Center(
                heightFactor: 1,
                child: _buildMovingCard(
                  media,
                  Size(width, height),
                  keyboardOpen: keyboard > 0,
                ),
              ),
            ),
            Positioned(
              left: safe.left,
              right: safe.right,
              top: safe.top,
              bottom: bottom + AssistantSheetControls.voiceHeight,
              child: const _Notices(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMovingCard(
    MediaQueryData media,
    Size maxSize, {
    required bool keyboardOpen,
  }) => AnimatedBuilder(
    animation: _position,
    builder: (_, child) => FractionalTranslation(
      translation: Offset(0, 1.1 * (1 - _position.value)),
      child: child,
    ),
    child: MediaQuery(
      data: media.copyWith(
        size: maxSize,
        padding: EdgeInsets.zero,
        viewInsets: EdgeInsets.zero,
        viewPadding: EdgeInsets.zero,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints.loose(maxSize),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onVerticalDragUpdate: _drag,
          onVerticalDragEnd: _endDrag,
          child: _buildCard(keyboardOpen: keyboardOpen),
        ),
      ),
    ),
  );

  Widget _buildCard({required bool keyboardOpen}) {
    const radius = BorderRadius.all(Radius.circular(32));
    return DecoratedBox(
      key: _card,
      decoration: const BoxDecoration(
        borderRadius: radius,
        boxShadow: [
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
        child: ListenableBuilder(
          listenable: _controller,
          builder: (context, _) {
            final chat = _controller.chat;
            return Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _Header(
                  conversation: chat.activeConversation,
                  onChooseChat: _chooseChat,
                  onOpenApp: widget.onOpenApp,
                ),
                Flexible(
                  child: ChatDraftScope(
                    key: ObjectKey(chat.page),
                    page: chat.page,
                    child: ConversationScreen.fromController(
                      controller: chat,
                      onOpenMenu: null,
                      spokenReply: _controller.spokenReply,
                      resizeKeys: _resizeKeys,
                      controls: AssistantSheetControls(
                        controller: _controller,
                        seatKey: _seat,
                        keyboardOpen: keyboardOpen,
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const new({
    required this.conversation,
    required this.onChooseChat,
    required this.onOpenApp,
  });

  final Conversation? conversation;
  final VoidCallback onChooseChat;
  final VoidCallback onOpenApp;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 10, 4),
      child: Row(
        children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: _TitleButton(
                conversation: conversation,
                onPressed: onChooseChat,
              ),
            ),
          ),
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

class _TitleButton extends StatelessWidget {
  const new({required this.conversation, required this.onPressed});

  final Conversation? conversation;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final style = ApolloTypography.barTitle(colors);
    return Semantics(
      button: true,
      hint: 'Choose a chat',
      child: ApolloInkWell(
        onTap: onPressed,
        borderRadius: BorderRadius.circular(14),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 6,
            children: [
              Flexible(
                child: switch (conversation) {
                  final chat? => ConversationPreview.title(chat, style: style),
                  null => Text(
                    'New chat',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style,
                  ),
                },
              ),
              Icon(
                Icons.keyboard_arrow_down_rounded,
                size: 18,
                color: colors.ink2,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shows snack bars above the orb, which Android draws over Flutter.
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

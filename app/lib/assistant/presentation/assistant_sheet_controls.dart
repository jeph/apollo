import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/live_button.dart';
import 'package:apollo/assistant/presentation/live_introduction.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/assistant/presentation/live_notice_line.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/smooth_height.dart';
import 'package:material_ui/material_ui.dart';

/// The text field, and what can be in its place or above it.
class AssistantSheetControls extends StatefulWidget {
  const new({
    required this.controller,
    required this.focus,
    required this.keyboardOpen,
    super.key,
  });

  /// Its height while it holds a single line of text.
  static const height = 68.0;

  final AssistantController controller;
  final FocusNode focus;
  final bool keyboardOpen;

  @override
  State<AssistantSheetControls> createState() => _AssistantSheetControlsState();
}

class _AssistantSheetControlsState extends State<AssistantSheetControls> {
  AssistantController get _controller => widget.controller;

  /// Not while a list is open, or the user types an answer into the prompt
  /// above.
  bool get _showsComposer =>
      _controller.place == AssistantPlace.chat &&
      !(widget.keyboardOpen &&
          _controller.chat.activePrompt != null &&
          !widget.focus.hasFocus);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _build(
      context,
      roomAboveField: math.max(
        0,
        constraints.maxHeight -
            MediaQuery.textScalerOf(context)
                .scale(AssistantSheetControls.height),
      ),
    ),
  );

  Widget _build(BuildContext context, {required double roomAboveField}) {
    final introducing = _controller.isIntroducingLive;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmoothHeight(
          alignment: Alignment.topCenter,
          child: _controller.offersScreenAccess
              ? _ScreenAccessLine(onAllow: _controller.allowScreenAccess)
              : const SizedBox(width: double.infinity),
        ),
        SmoothHeight(
          alignment: Alignment.topCenter,
          child: switch (_controller.liveNotice) {
            null => const SizedBox(width: double.infinity),
            final notice => ConstrainedBox(
              key: ValueKey(notice),
              constraints: BoxConstraints(maxHeight: roomAboveField),
              child: LiveNoticeLine(notice: notice, onRemedy: _remedy),
            ),
          },
        ),
        Flexible(
          child: SmoothHeight(
            alignment: Alignment.bottomCenter,
            child: Stack(
              children: [
                // Stays focused, so that the keyboard stays where it is.
                ListenableBuilder(
                  listenable: widget.focus,
                  builder: (_, child) => Visibility(
                    visible: !introducing && _showsComposer,
                    maintainState: true,
                    maintainFocusability: true,
                    child: child!,
                  ),
                  child: _composer(),
                ),
                if (introducing)
                  LiveIntroduction(
                    offersSharing: _controller.offersScreenSharing,
                    startsSharing: _controller.wantsLiveScreen,
                    onStart: () =>
                        unawaited(_controller.acceptLiveIntroduction()),
                    onDecline: _controller.declineLiveIntroduction,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  void _remedy(LiveRemedy remedy) => unawaited(_controller.remedyLive(remedy));

  Widget _composer() {
    final chat = _controller.chat;
    return ChatDraftScope(
      key: ObjectKey(chat.page),
      page: chat.page,
      composerFocus: widget.focus,
      allowScreenshot: true,
      child: ChatComposer(
        padding: const EdgeInsets.all(8),
        placeholder: _controller.isLiveStarting
            ? 'Starting Live'
            : _controller.isNewChat
            ? 'Ask ${context.agentName}'
            : 'Ask a follow-up',
        connectionSnapshot: chat.connectionSnapshot,
        slashCommands: chat.slashCommands,
        errorText: chat.composerError,
        pendingMessages: chat.activePendingMessages,
        onTakeQueuedMessage: _controller.takeQueuedMessage,
        isWorking: chat.isActiveConversationWorking,
        isStopping: chat.isActiveConversationStopping,
        onStop: _controller.stopWork,
        live: LiveButton(
          isStarting: _controller.isLiveStarting,
          isBlocked: _controller.isLiveBlocked,
          onStart: () => unawaited(_controller.startLive()),
          onCancel: _controller.hangUpLive,
        ),
        share: _controller.offersScreenSharing && !_controller.isLiveStarting
            ? ShareScreenButton(
                isBlocked: _controller.isLiveBlocked,
                onPressed: () =>
                    unawaited(_controller.startLive(sharesScreen: true)),
              )
            : null,
        onSubmit: _controller.submit,
      ),
    );
  }
}

class _ScreenAccessLine extends StatefulWidget {
  const new({required this.onAllow});

  final Future<void> Function() onAllow;

  @override
  State<_ScreenAccessLine> createState() => _ScreenAccessLineState();
}

class _ScreenAccessLineState extends State<_ScreenAccessLine> {
  bool _asking = false;
  bool _wasRefused = false;

  Future<void> _ask() async {
    setState(() => _asking = true);
    await widget.onAllow();
    if (!mounted) return;
    setState(() {
      _asking = false;
      _wasRefused = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 12, 0),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _wasRefused
                  ? 'Android didn’t allow Hermes to see your screen'
                  : 'Hermes can’t see your screen yet',
              style: ApolloTypography.message(colors)
                  .copyWith(color: colors.ink2),
            ),
            TextButton(
              onPressed: _asking ? null : () => unawaited(_ask()),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: _asking
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      _wasRefused ? 'Try again' : 'Allow',
                      style: ApolloTypography.segmentLabel(colors.accent),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/live_button.dart';
import 'package:apollo/assistant/presentation/live_introduction.dart';
import 'package:apollo/assistant/presentation/live_notice.dart';
import 'package:apollo/assistant/presentation/live_notice_line.dart';
import 'package:apollo/assistant/presentation/microphone_status.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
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
  static const _padding = EdgeInsets.all(8);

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
    final problem = _controller.problem;
    final recording = _controller.isRecording;
    final introducing = _controller.isIntroducingLive;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SmoothHeight(
          alignment: Alignment.topCenter,
          child: problem == null
              ? const SizedBox(width: double.infinity)
              : _ProblemLine(
                  key: ValueKey(problem),
                  problem: problem,
                  onResolve: _controller.resolveProblem,
                ),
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
        SmoothHeight(
          alignment: Alignment.topCenter,
          child: _controller.isDictating
              ? MicrophoneStatus(soundLevel: _controller.soundLevel)
              : const SizedBox(width: double.infinity),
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
                    visible: !recording && !introducing && _showsComposer,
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
                if (recording)
                  Padding(
                    padding: _padding,
                    child: _RecordingBar(
                      onCancel: _controller.cancelRecording,
                      onSend: () => unawaited(_controller.finishTalking()),
                    ),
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
    final listening = _controller.mood == AssistantMood.listening;
    return ChatDraftScope(
      key: ObjectKey(chat.page),
      page: chat.page,
      composerFocus: widget.focus,
      allowScreenshot: true,
      child: ChatComposer(
        padding: _padding,
        placeholder: _controller.isLiveStarting
            ? 'Starting Live'
            : listening
            ? 'Listening'
            : _controller.isNewChat
            ? 'Ask Apollo'
            : 'Ask a follow-up',
        connectionSnapshot: chat.connectionSnapshot,
        slashCommands: chat.slashCommands,
        errorText: chat.composerError,
        pendingMessages: chat.activePendingMessages,
        onTakeQueuedMessage: _controller.takeQueuedMessage,
        isWorking: chat.isActiveConversationWorking,
        isStopping: chat.isActiveConversationStopping,
        onStop: _controller.stopWork,
        talk: (
          label: switch (_controller.mood) {
            AssistantMood.listening => 'Stop listening',
            AssistantMood.speaking => 'Interrupt',
            AssistantMood.resting || AssistantMood.working => 'Talk',
          },
          active: _controller.isDictating,
          soundLevel: _controller.soundLevel,
          onPressed: () => unawaited(
            listening ? _controller.finishTalking() : _controller.talk(),
          ),
          onSend: listening ? _controller.sendWords : null,
        ),
        live: _controller.offersLive
            ? LiveButton(
                isStarting: _controller.isLiveStarting,
                isBlocked: _controller.isLiveBlocked,
                onStart: () => unawaited(_controller.startLive()),
                onCancel: _controller.hangUpLive,
              )
            : null,
        share: _controller.offersScreenSharing && !_controller.isLiveStarting
            ? ShareScreenButton(
                isBlocked: _controller.isLiveBlocked,
                onPressed: () =>
                    unawaited(_controller.startLive(sharesScreen: true)),
              )
            : null,
        onEdited: _controller.edited,
        onSubmit: _controller.submit,
      ),
    );
  }
}

class _RecordingTime extends StatefulWidget {
  const new();

  @override
  State<_RecordingTime> createState() => _RecordingTimeState();
}

class _RecordingTimeState extends State<_RecordingTime> {
  late final Timer _clock;

  @override
  void initState() {
    super.initState();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _clock.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    formatVoiceDuration(Duration(seconds: _clock.tick)),
    style: ApolloTypography.message(context.apolloColors),
  );
}

class _RecordingBar extends StatelessWidget {
  const new({required this.onCancel, required this.onSend});

  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          child: Text(
            'Hermes will transcribe this',
            textAlign: TextAlign.center,
            style: ApolloTypography.caption(colors)
                .copyWith(fontSize: 13, height: 20 / 13, color: colors.ink2),
          ),
        ),
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: colors.sunk,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(
            spacing: 10,
            children: [
              ApolloRoundIconButton(
                tooltip: 'Cancel voice message',
                transparent: true,
                onPressed: onCancel,
                icon: Icon(Icons.close_rounded, color: colors.ink2),
              ),
              const _RecordingTime(),
              const Expanded(child: _Wave()),
              SizedBox.square(
                dimension: 40,
                child: IconButton.filled(
                  tooltip: 'Send voice message',
                  onPressed: onSend,
                  icon: const Icon(Icons.arrow_upward_rounded, size: 20),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _Wave extends StatelessWidget {
  const new();

  static const _bars = 24;

  static double _height(int bar) => 6 + 24 * math.sin(bar * 0.9).abs();

  @override
  Widget build(BuildContext context) => FittedBox(
    fit: BoxFit.scaleDown,
    child: Row(
      spacing: 3,
      children: [
        for (var bar = 0; bar < _bars; bar++)
          Container(
            width: 3,
            height: _height(bar),
            decoration: BoxDecoration(
              color: context.apolloColors.accent,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
      ],
    ),
  );
}

class _ProblemLine extends StatefulWidget {
  const new({required this.problem, required this.onResolve, super.key});

  final AssistantProblem problem;
  final Future<void> Function() onResolve;

  @override
  State<_ProblemLine> createState() => _ProblemLineState();
}

class _ProblemLineState extends State<_ProblemLine> {
  bool _resolving = false;
  bool _failed = false;

  Future<void> _resolve() async {
    setState(() => _resolving = true);
    await widget.onResolve();
    if (!mounted) return;
    setState(() {
      _resolving = false;
      _failed = true;
    });
  }

  ({String message, String action}) get _text => switch (widget.problem) {
    AssistantProblem.microphone when _failed => (
      message: 'Turn on the microphone for Apollo in Android’s settings',
      action: 'Try again',
    ),
    AssistantProblem.microphone => (
      message: 'Apollo can’t use the microphone',
      action: 'Allow',
    ),
    AssistantProblem.language when _failed => (
      message: 'The download didn’t finish',
      action: 'Try again',
    ),
    AssistantProblem.language => (
      message: 'Your language isn’t on this phone yet',
      action: 'Download',
    ),
    AssistantProblem.speech => (
      message: 'Apollo couldn’t hear you',
      action: 'Try again',
    ),
    AssistantProblem.screenAccess when _failed => (
      message: 'Android didn’t allow Hermes to see your screen',
      action: 'Try again',
    ),
    AssistantProblem.screenAccess => (
      message: 'Hermes can’t see your screen yet',
      action: 'Allow',
    ),
    AssistantProblem.unsent => (
      message: 'Couldn’t send your message. Check the phone’s storage',
      action: 'Try again',
    ),
    AssistantProblem.recordingTooLong => (
      message:
          'Keep voice messages under ${maxVoiceMessageDuration.inMinutes} '
          'minutes',
      action: 'Try again',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final (:message, :action) = _text;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 6, 12, 0),
        child: Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              message,
              style: ApolloTypography.message(colors)
                  .copyWith(color: colors.ink2),
            ),
            TextButton(
              onPressed: _resolving ? null : () => unawaited(_resolve()),
              style: TextButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: _resolving
                  ? const SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Text(
                      action,
                      style: ApolloTypography.segmentLabel(colors.accent),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_formatting.dart';
import 'package:material_ui/material_ui.dart';

class AssistantSheetControls extends StatelessWidget {
  const new({
    required this.controller,
    required this.seatKey,
    required this.keyboardOpen,
    super.key,
  });

  static const voiceHeight = 142.0;
  static const _rowHeight = 104.0;
  static const _seatSize = 84.0;
  static const _detailsHeightShare = 0.4;

  final AssistantController controller;
  final GlobalKey seatKey;
  final bool keyboardOpen;

  @override
  Widget build(BuildContext context) {
    final chat = controller.chat;
    final hasPrompt = chat.activePrompt != null;
    if (hasPrompt && (controller.isTyping || keyboardOpen)) {
      return const SizedBox.shrink();
    }
    return controller.isTyping ? _composer() : _voice(context);
  }

  Widget _composer() {
    final chat = controller.chat;
    return ChatComposer(
      autofocus: true,
      placeholder: 'Message Hermes',
      connectionSnapshot: chat.connectionSnapshot,
      slashCommands: chat.slashCommands,
      errorText: chat.composerError,
      pendingMessages: chat.activePendingMessages,
      onTakeQueuedMessage: chat.takeQueuedMessage,
      isWorking: chat.isActiveConversationWorking,
      isStopping: chat.isActiveConversationStopping,
      onStop: () async => controller.tap(),
      onTalk: () => unawaited(controller.talk()),
      onSubmit: controller.submit,
    );
  }

  Widget _voice(BuildContext context) {
    final colors = context.apolloColors;
    final recording = controller.isRecording;
    final listening = controller.mood == AssistantMood.listening && !recording;
    final problem = controller.problem;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight:
                    MediaQuery.sizeOf(context).height * _detailsHeightShare,
              ),
              child: SingleChildScrollView(
                primary: false,
                reverse: true,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (problem != null)
                      _ProblemLine(
                        key: ValueKey(problem),
                        problem: problem,
                        onResolve: controller.resolveProblem,
                      ),
                    if (recording)
                      const _LargeText(child: _RecordingTime())
                    else if (listening || controller.liveWords.isNotEmpty)
                      _LargeText(
                        child: _LiveWords(
                          words: controller.liveWords,
                          showCaret: listening,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (recording)
            _RecordingBar(
              onCancel: controller.stopTalking,
              onSend: controller.tap,
            )
          else
            SizedBox(height: _rowHeight, child: _orbRow(colors)),
          Padding(
            padding: EdgeInsets.only(top: recording ? 12 : 0),
            child: Text(
              recording ? 'Hermes will transcribe this' : _hint,
              textAlign: TextAlign.center,
              style: ApolloTypography.caption(colors)
                  .copyWith(fontSize: 13, height: 20 / 13, color: colors.ink2),
            ),
          ),
        ],
      ),
    );
  }

  Widget _orbRow(ApolloColors colors) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      ApolloRoundIconButton(
        tooltip: 'Type instead',
        transparent: true,
        onPressed: controller.startTyping,
        icon: Icon(Icons.keyboard_outlined, color: colors.ink2),
      ),
      Semantics(
        button: true,
        label: _orbLabel,
        onTap: controller.tap,
        child: SizedBox.square(key: seatKey, dimension: _seatSize),
      ),
      ApolloRoundIconButton(
        tooltip: 'Close',
        transparent: true,
        onPressed: () => unawaited(controller.close()),
        icon: Icon(Icons.remove_rounded, color: colors.ink2),
      ),
    ],
  );

  String get _hint => switch (controller.mood) {
    AssistantMood.listening => 'Listening',
    AssistantMood.working => 'Tap to stop',
    AssistantMood.speaking =>
      controller.canTalkOverReply
          ? 'Talk or tap to interrupt'
          : 'Tap to interrupt',
    AssistantMood.resting || AssistantMood.unread => 'Tap to talk',
  };

  String get _orbLabel => switch (controller.mood) {
    AssistantMood.listening => 'Send now',
    AssistantMood.working => 'Stop',
    AssistantMood.speaking => 'Interrupt',
    AssistantMood.resting || AssistantMood.unread => 'Talk',
  };
}

class _LargeText extends StatelessWidget {
  const new({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 70),
    alignment: AlignmentDirectional.topStart,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
    child: DefaultTextStyle(
      style: ApolloTypography.body(context.apolloColors)
          .copyWith(fontSize: 23, height: 1.35, letterSpacing: -0.025 * 23),
      child: child,
    ),
  );
}

class _LiveWords extends StatelessWidget {
  const new({required this.words, required this.showCaret});

  final String words;
  final bool showCaret;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: words,
      children: [
        if (showCaret)
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: Container(
              width: 2,
              height: 24,
              margin: const EdgeInsetsDirectional.only(start: 3),
              color: context.apolloColors.accent,
            ),
          ),
      ],
    ),
  );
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
  Widget build(BuildContext context) =>
      Text(formatVoiceDuration(Duration(seconds: _clock.tick)));
}

class _RecordingBar extends StatelessWidget {
  const new({required this.onCancel, required this.onSend});

  final VoidCallback onCancel;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Container(
      padding: const EdgeInsets.all(5),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(27),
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
          const Expanded(child: _Wave()),
          IconButton.filled(
            tooltip: 'Send voice message',
            onPressed: onSend,
            icon: const Icon(Icons.arrow_upward_rounded, size: 22),
          ),
        ],
      ),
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
        padding: const EdgeInsets.symmetric(horizontal: 6),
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

import 'dart:async';

import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/live_introduction.dart';
import 'package:apollo/assistant/presentation/live_notice_line.dart';
import 'package:material_ui/material_ui.dart';

/// Shows in Apollo what the assistant's card would say when no call starts.
Future<void> showLiveQuestion(
  BuildContext context,
  AssistantController assistant,
) async {
  await showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _LiveQuestion(assistant),
  );
  assistant.dismissLiveQuestion();
}

class _LiveQuestion extends StatefulWidget {
  const new(this.assistant);

  final AssistantController assistant;

  @override
  State<_LiveQuestion> createState() => _LiveQuestionState();
}

class _LiveQuestionState extends State<_LiveQuestion> {
  late Widget _question = _build();

  @override
  void initState() {
    super.initState();
    widget.assistant.addListener(_follow);
  }

  @override
  void dispose() {
    widget.assistant.removeListener(_follow);
    super.dispose();
  }

  /// Keeps the last question while the sheet leaves.
  void _follow() {
    if (widget.assistant.asksInApp) {
      setState(() => _question = _build());
      return;
    }
    widget.assistant.removeListener(_follow);
    if (ModalRoute.of(context)!.isCurrent) Navigator.of(context).pop();
  }

  Widget _build() {
    final assistant = widget.assistant;
    return switch (assistant.liveNotice) {
      final notice? => LiveNoticeLine(
        notice: notice,
        onRemedy: (remedy) => unawaited(assistant.remedyLive(remedy)),
      ),
      null => LiveIntroduction(
        offersSharing: assistant.offersScreenSharing,
        startsSharing: assistant.wantsLiveScreen,
        onStart: () => unawaited(assistant.acceptLiveIntroduction()),
        onDecline: assistant.dismissLiveQuestion,
      ),
    };
  }

  @override
  Widget build(BuildContext context) => SafeArea(top: false, child: _question);
}

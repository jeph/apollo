import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/shared/clipboard_copy_feedback.dart';
import 'package:material_ui/material_ui.dart';

class LogScope extends InheritedWidget {
  const new({
    required this.history,
    required this.device,
    required super.child,
    super.key,
  });

  final LogHistory history;
  final String device;

  static LogScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<LogScope>();

  Future<String> report() async {
    final entries = await history.read();
    return '$device\n'
        'Recent problems, without messages, addresses or credentials. '
        'Times are in UTC.\n\n'
        '${entries.isEmpty ? 'Nothing has been logged yet.\n' : entries}';
  }

  @override
  bool updateShouldNotify(LogScope oldWidget) =>
      oldWidget.history != history || oldWidget.device != device;
}

class CopyLogsButton extends StatefulWidget {
  const new({super.key});

  @override
  State<CopyLogsButton> createState() => _CopyLogsButtonState();
}

class _CopyLogsButtonState extends State<CopyLogsButton>
    with ClipboardCopyFeedbackMixin {
  Future<void> _copy(LogScope logs) async =>
      await copyTextWithFeedback(await logs.report());

  @override
  Widget build(BuildContext context) {
    final logs = LogScope.maybeOf(context);
    if (logs == null) return const SizedBox.shrink();
    return TextButton(
      onPressed: () => unawaited(_copy(logs)),
      child: Text(
        isCopied ? 'Logs copied' : 'Copy logs',
        style: ApolloTypography.quietButtonLabel(context.apolloColors.ink2),
      ),
    );
  }
}

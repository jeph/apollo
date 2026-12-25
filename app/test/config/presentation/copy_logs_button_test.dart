import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/config/domain/app_logger.dart';
import 'package:apollo/config/presentation/copy_logs_button.dart';
import 'package:apollo/shared/clipboard_copy_feedback.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _History implements LogHistory {
  const new(this.entries);

  final String entries;

  @override
  Future<String> read() async => entries;
}

void main() {
  group('CopyLogsButton', () {
    Future<String> copy(WidgetTester tester, String entries) async {
      late String copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call case MethodCall(
            method: 'Clipboard.setData',
            arguments: {'text': final String text},
          )) {
            copied = text;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(
        LogScope(
          history: _History(entries),
          device: 'Apollo on android 16',
          child: MaterialApp(
            theme: ApolloTheme.light(),
            home: const Scaffold(body: CopyLogsButton()),
          ),
        ),
      );
      await tester.tap(find.text('Copy logs'));
      await tester.pump();
      return copied;
    }

    testWidgets('should copy the device and its log and confirm it', (
      tester,
    ) async {
      final copied = await copy(tester, 'WARNING gateway: Dropped\n');

      expect(copied, startsWith('Apollo on android 16\n'));
      expect(copied, endsWith('\n\nWARNING gateway: Dropped\n'));
      expect(find.text('Logs copied'), findsOneWidget);

      await tester.pump(copiedFeedbackDuration);
      expect(find.text('Copy logs'), findsOneWidget);
    });

    testWidgets('should say so when nothing has been logged', (tester) async {
      expect(
        await copy(tester, ''),
        endsWith('Nothing has been logged yet.\n'),
      );
      await tester.pump(copiedFeedbackDuration);
    });
  });
}

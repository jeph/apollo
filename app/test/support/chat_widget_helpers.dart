import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/chat/domain/shared_content.dart';
import 'package:apollo/chat/presentation/chat_composer.dart';
import 'package:apollo/chat/presentation/chat_controller.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'appearance_fakes.dart';
import 'chat_fakes.dart';
import 'pairing_fakes.dart';

Widget withDraftScope(BuildContext _, Widget? child) =>
    ChatDraftScope(page: ChatPage(), child: child!);

Widget buildChatShell(
  TestChatStack stack, {
  ThemeData? theme,
  VoidCallback? onPairDifferentGateway,
  VoidCallback? onUnpair,
  BubbleController? bubbles,
  SharedContentReceiver? sharedContentReceiver,
  AssistantController? assistantController,
}) {
  final appearance = AppearanceController(
    repository: MemoryAppearanceRepository(),
  );
  addTearDown(appearance.dispose);
  return MaterialApp(
    theme: theme ?? ApolloTheme.dark(),
    home: ChatShell(
      appearanceController: appearance,
      chatController: stack.controller,
      gateway: buildTestPairedGateway(),
      onCheckConnection: () {},
      onPairDifferentGateway: onPairDifferentGateway ?? () {},
      onUnpair: onUnpair ?? () {},
      bubbles: bubbles,
      sharedContentReceiver: sharedContentReceiver,
      assistantController: assistantController,
    ),
  );
}

void usePhoneSize() => useWindowSize(const Size(390, 844));

void useWindowSize(Size size) {
  final view =
      TestWidgetsFlutterBinding.ensureInitialized()
          .platformDispatcher
          .views
          .single
        ..devicePixelRatio = 1
        ..physicalSize = size;
  addTearDown(view.reset);
}

/// Counts the frames that the app asks for on a display with [hertz].
Future<int> countFrames(
  WidgetTester tester,
  Duration duration, {
  int hertz = 120,
}) async {
  final refresh = Duration(
    microseconds: Duration.microsecondsPerSecond ~/ hertz,
  );
  var frames = 0;
  for (var passed = Duration.zero; passed < duration; passed += refresh) {
    await tester.binding.delayed(refresh);
    if (!tester.binding.hasScheduledFrame) continue;
    frames++;
    await tester.pump();
  }
  return frames;
}

Future<void> settleLiveStreams(
  WidgetTester tester, {
  bool settleAnimations = true,
}) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  if (settleAnimations) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 300));
  }
}

ValueGetter<String?> recordClipboard(WidgetTester tester) {
  String? copied;
  final messenger = tester.binding.defaultBinaryMessenger
    ..setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method != 'Clipboard.setData') return null;
      copied = (call.arguments as Map<Object?, Object?>)['text'] as String?;
      return null;
    });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return () => copied;
}

import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/appearance_fakes.dart';
import '../support/chat_fakes.dart';
import '../support/chat_widget_helpers.dart';
import '../support/pairing_fakes.dart';

void main() {
  group('Floating chat', () {
    const channel = MethodChannel('apollo/bubbles');
    final input = find.byKey(const ValueKey('chat-composer-input'));
    late TestChatStack stack;
    late BubbleController bubbles;
    const left = {'right': false, 'fraction': 0.25};
    Object? anchor;
    setUp(usePhoneSize);
    setUp(() async {
      anchor = null;
      stack = await TestChatStack.open();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'dismiss') anchor = null;
            return {'enabled': true, 'anchor': anchor};
          });
      bubbles = BubbleController(const AndroidBubbles(channel));
      await bubbles.initialize();
    });
    tearDown(() async {
      bubbles.dispose();
      await stack.dispose();
    });
    Future<void> event(
      WidgetTester tester,
      String method,
      Object? value,
    ) async {
      if (method == 'visibility') anchor = value;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, value)),
        null,
      );
      await settleLiveStreams(tester, settleAnimations: false);
    }

    Future<void> launch(WidgetTester tester) async {
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: ApolloTheme.dark(),
          home: ChatShell(
            appearanceController: appearance,
            chatController: stack.controller,
            gateway: buildTestPairedGateway(),
            connectionStatus: GatewayConnectionStatus.connected,
            onCheckConnection: () {},
            onPairDifferentGateway: () {},
            onUnpair: () {},
            bubbles: bubbles,
          ),
        ),
      );
      await settleLiveStreams(tester);
    }

    testWidgets('should open below the bubble on its side of a wide screen', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1000, 800);
      await launch(tester);
      final panel = find.byType(ConversationsScreen);
      await event(tester, 'visibility', left);
      expect(tester.getTopLeft(panel), const Offset(8, 240));

      await event(tester, 'visibility', null);
      await event(tester, 'visibility', {'right': true, 'fraction': 0.5});
      expect(tester.getTopRight(panel), const Offset(992, 440));
    });

    testWidgets('should lift a low bubble above the keyboard and return it', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', {'right': true, 'fraction': 0.9});
      final panel = find.byType(ConversationsScreen);
      final original = tester.getRect(panel);
      expect(original.bottom, 844);
      expect(original.height, greaterThanOrEqualTo(260));

      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      await tester.pumpAndSettle();
      expect(tester.getRect(panel).bottom, 524);
      expect(tester.getRect(panel).height, original.height);

      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getRect(panel), original);
    });

    testWidgets('should preserve the main draft when asking in a new bubble', (
      tester,
    ) async {
      await launch(tester);
      await tester.enterText(input, 'Main draft');
      await event(tester, 'visibility', left);
      expect(find.text('Conversations'), findsOneWidget);
      expect(input, findsNothing);
      await tester.tap(find.text('New conversation'));
      await tester.pumpAndSettle();
      expect(find.text('Ask anything'), findsOneWidget);
      await tester.enterText(input, 'Tokyo train');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(stack.gatewayClient.sentMessages.single.text, 'Tokyo train');
      expect(find.text('Ask a follow-up'), findsOneWidget);
      await event(tester, 'visibility', null);
      expect(find.text('Main draft'), findsOneWidget);
      expect(stack.controller.activeConversationId, isNull);
    });
    testWidgets(
      'should dismiss the bubble before going back in the main chat',
      (tester) async {
        await launch(tester);
        stack.controller.openConversation('trip');
        await settleLiveStreams(tester);
        await tester.enterText(input, 'Trip draft');
        await event(tester, 'visibility', left);
        await tester.binding.handlePopRoute();
        await settleLiveStreams(tester);
        expect(find.text('Trip draft'), findsOneWidget);
        expect(stack.controller.activeConversationId, 'trip');
        await tester.binding.handlePopRoute();
        await settleLiveStreams(tester);
        expect(stack.controller.activeConversationId, isNull);
      },
    );
    testWidgets('should keep bubble drafts when the relay is down', (
      tester,
    ) async {
      stack.gatewayClient.connectError = const ChatGatewayUnavailableException(
        'relay offline',
        reason: ChatUnreachableReason.relay,
      );
      await launch(tester);
      await event(tester, 'visibility', left);
      await event(tester, 'select', null);
      expect(find.text("Can't reach the relay"), findsOneWidget);
      await tester.enterText(input, 'Tokyo train');
      await tester.pump();
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester);
      expect(find.text('Ask a follow-up'), findsNothing);
      expect(stack.controller.conversations, isEmpty);
      stack.gatewayClient.connectError = null;
      expect(stack.delayScheduler.fireNext(), isTrue);
      await settleLiveStreams(tester);
      expect(find.text("Can't reach the relay"), findsNothing);
      expect(find.text('Tokyo train'), findsOneWidget);
      expect(stack.gatewayClient.sentMessages, isEmpty);
      await tester.tap(find.byTooltip('Send message'));
      await settleLiveStreams(tester, settleAnimations: false);
      expect(stack.gatewayClient.sentMessages.single.text, 'Tokyo train');
    });
    testWidgets('should keep a reply draft until its bubble closes', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', left);
      await event(tester, 'select', 'trip');
      await tester.enterText(input, 'Follow up');
      await tester.pump();
      await tester.drag(
        find.bySemanticsLabel('Expand thread'),
        const Offset(0, -130),
      );
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Collapse thread'), findsOneWidget);
      expect(find.text('Follow up'), findsOneWidget);
      await event(tester, 'close', 'other');
      expect(find.text('Follow up'), findsOneWidget);
      await event(tester, 'close', 'trip');
      expect(find.text('Conversations'), findsOneWidget);
      expect(input, findsNothing);
    });
    testWidgets('should always reopen Conversations even with a chat open', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', left);
      await event(tester, 'select', 'trip');
      await event(tester, 'select', '');
      expect(find.text('Conversations'), findsOneWidget);
      await event(tester, 'select', 'trip');
      expect(input, findsOneWidget);
      await event(tester, 'visibility', null);
      await event(tester, 'visibility', left);
      expect(find.text('Conversations'), findsOneWidget);
      expect(input, findsNothing);
      expect(stack.gatewayClient.sentMessages, isEmpty);
    });
    testWidgets('should open the shared Inbox through the switcher', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', left);
      await event(tester, 'select', '');
      await tester.tap(find.byKey(const ValueKey('inbox-row')));
      await settleLiveStreams(tester);
      expect(find.text('No messages from Hermes yet'), findsOneWidget);
      await event(tester, 'select', null);
      expect(input, findsOneWidget);
    });
  });
}

import 'dart:async';

import 'package:apollo/appearance/presentation/ambient_animation.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/data/shared_content_receiver.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/presentation/chat_shell.dart';
import 'package:apollo/chat/presentation/conversation_avatar.dart';
import 'package:apollo/chat/presentation/conversation_screen.dart';
import 'package:apollo/chat/presentation/conversations_screen.dart';
import 'package:apollo/notifications/presentation/in_app_banner.dart';
import 'package:apollo/overlay/data/android_bubbles.dart';
import 'package:apollo/overlay/presentation/bubble_controller.dart';
import 'package:apollo/overlay/presentation/bubble_layer.dart';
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
    var expanded = false;
    String? selected;
    String? collapseTarget;
    var synced = false;
    var threads = <Object?>[];
    final unreadFrames = <List<Object?>>[];
    final unreadThreads = <Object?>{};
    setUp(usePhoneSize);
    setUp(() async {
      expanded = false;
      selected = null;
      collapseTarget = null;
      synced = false;
      threads = [];
      unreadFrames.clear();
      unreadThreads.clear();
      stack = await TestChatStack.open();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'dismiss') expanded = false;
            if (call.method == 'render') {
              final frame = call.arguments as Map<Object?, Object?>;
              selected = frame['selected'] as String?;
              collapseTarget = frame['collapseTarget'] as String?;
              synced = frame['synced'] == true;
              unreadFrames.add(frame['unreadChats']! as List<Object?>);
              threads = frame['threads']! as List<Object?>;
              for (final thread in threads) {
                if (thread case {'id': final id, 'status': 'unread'}) {
                  unreadThreads.add(id);
                }
              }
            }
            return {'enabled': true, 'expanded': expanded};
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
      Object? value, {
      bool firstFrameOnly = false,
    }) async {
      if (method == 'visibility') expanded = value == true;
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall(method, value)),
        null,
      );
      if (firstFrameOnly) {
        await tester.pump();
      } else {
        await settleLiveStreams(tester, settleAnimations: false);
      }
    }

    Future<void> launch(WidgetTester tester) async {
      const shareChannel = MethodChannel('apollo/share');
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        shareChannel,
        (call) async => null,
      );
      final receiver = MethodChannelSharedContentReceiver(
        shareChannel,
        publishDestinations: false,
      );
      addTearDown(receiver.dispose);
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      await tester.pumpWidget(
        AmbientScope(
          child: MaterialApp(
            theme: ApolloTheme.dark(),
            home: ChatShell(
              appearanceController: appearance,
              chatController: stack.controller,
              gateway: buildTestPairedGateway(),
              onCheckConnection: () {},
              onPairDifferentGateway: () {},
              onUnpair: () {},
              bubbles: bubbles,
              sharedContentReceiver: receiver,
            ),
          ),
        ),
      );
      await settleLiveStreams(tester);
    }

    testWidgets(
      'should leave the covered chat alone and take shortcuts back after it',
      (tester) async {
        Future<void> newChatShortcut() async {
          await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
          await tester.sendKeyEvent(LogicalKeyboardKey.keyN);
          await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
          await settleLiveStreams(tester);
        }

        await launch(tester);
        stack.controller.openInbox();
        await settleLiveStreams(tester);
        await event(tester, 'visibility', true);
        await event(tester, 'select', null);
        await tester.showKeyboard(input);
        await newChatShortcut();
        final covered = stack.controller.showingInbox;

        await event(tester, 'visibility', false);
        await newChatShortcut();

        expect((covered, stack.controller.showingInbox), (true, false));
      },
    );

    testWidgets(
      'should fill a wide screen below the row and dismiss above the chat',
      (tester) async {
        tester.view.physicalSize = const Size(1000, 800);
        await launch(tester);
        await event(tester, 'visibility', true);
        final panel = tester.getRect(find.byType(ConversationsScreen));
        expect(panel, const Rect.fromLTRB(0, 88, 1000, 800));
        await event(tester, 'select', 'trip');
        expect(tester.getRect(find.byType(ConversationScreen)), panel);
        final history = find.descendant(
          of: find.byType(ConversationScreen),
          matching: find.byType(CustomScrollView),
        );
        expect(tester.getTopLeft(history).dy, greaterThan(panel.top));
        await tester.tapAt(const Offset(500, 40));
        await tester.pumpAndSettle();
        expect(bubbles.expanded, isFalse);
      },
    );

    testWidgets(
      'should keep the bubble row at the top when the keyboard opens',
      (tester) async {
        await launch(tester);
        await event(tester, 'visibility', true);
        await event(tester, 'select', 'trip');
        final panel = find.byType(ConversationScreen);
        final original = tester.getRect(panel);
        expect(original, const Rect.fromLTRB(0, 88, 390, 844));
        tester.view.viewInsets = const FakeViewPadding(bottom: 320);
        await tester.pumpAndSettle();
        expect(tester.getRect(panel), const Rect.fromLTRB(0, 88, 390, 524));
        expect(tester.getBottomLeft(input).dy, lessThan(524));
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        expect(tester.getRect(panel), original);
      },
    );

    Future<void> share(WidgetTester tester, {required bool current}) async {
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        'apollo/share',
        channel.codec.encodeMethodCall(
          MethodCall('shared', {
            'text': 'A short question',
            'files': const <Object>[],
            'useCurrent': current,
          }),
        ),
        null,
      );
      await settleLiveStreams(tester);
    }

    testWidgets('should open a collapsed share in a fresh bubble', (
      tester,
    ) async {
      await launch(tester);
      await tester.enterText(input, 'Main draft');
      await event(tester, 'visibility', true);
      await share(tester, current: false);
      expect(find.text('A short question'), findsOneWidget);
      expect(find.text('New chat'), findsOneWidget);
      expect(stack.gatewayClient.sentMessages, isEmpty);
      await event(tester, 'visibility', false);
      expect(find.text('Main draft'), findsOneWidget);
      expect(find.text('To'), findsNothing);
    });

    testWidgets(
      'should append a share to an expanded thread without replacing its draft',
      (tester) async {
        await launch(tester);
        await event(tester, 'visibility', true);
        await event(tester, 'select', 'trip');
        await tester.enterText(input, 'Keep');
        await share(tester, current: true);
        expect(find.text('A short question'), findsOneWidget);
        expect(find.text('Keep'), findsOneWidget);
        await tester.tap(find.byTooltip('Send message'));
        await settleLiveStreams(tester, settleAnimations: false);
        final sent = stack.gatewayClient.sentMessages.single;
        expect(
          (sent.conversationId, sent.text),
          ('trip', 'Keep\n\nA short question'),
        );
      },
    );

    testWidgets('should preserve the main draft when asking in a new bubble', (
      tester,
    ) async {
      await launch(tester);
      await tester.enterText(input, 'Main draft');
      await event(tester, 'visibility', true);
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
      await event(tester, 'visibility', false);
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
        await event(tester, 'visibility', true);
        await tester.binding.handlePopRoute();
        await settleLiveStreams(tester);
        expect(find.text('Trip draft'), findsOneWidget);
        expect(stack.controller.activeConversationId, 'trip');
        await tester.binding.handlePopRoute();
        await settleLiveStreams(tester);
        expect(stack.controller.activeConversationId, isNull);
      },
    );
    testWidgets('should stop hidden activity frames and resume on collapse', (
      tester,
    ) async {
      const second = Duration(seconds: 1);
      await launch(tester);
      stack.controller.openConversation('trip');
      await settleLiveStreams(tester);
      stack.gatewayClient.emitEvent(
        ChatTurnEvent(
          conversationId: 'trip',
          status: ChatTurnStatus.started,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Thinking'), findsOneWidget);
      expect(await countFrames(tester, second), inInclusiveRange(8, 13));

      await event(tester, 'visibility', true);
      await event(tester, 'select', 'other');
      await tester.pump(second);
      await tester.pump();
      expect(find.text('Thinking'), findsNothing);
      expect(await countFrames(tester, second), 0);

      await event(tester, 'visibility', false);
      expect(find.text('Thinking'), findsOneWidget);
      expect(await countFrames(tester, second), inInclusiveRange(8, 13));
    });

    testWidgets(
      'should show live bubble replies without rebuilding the hidden reply '
      'and catch up on collapse',
      (tester) async {
        await launch(tester);
        stack.controller.openConversation('trip');
        await settleLiveStreams(tester);
        final now = stack.clock.now();
        void append(String delta) {
          stack.gatewayClient.emitEvent(
            ChatDeltaEvent(
              conversationId: 'trip',
              delta: delta,
              timestamp: now,
            ),
          );
        }

        stack.gatewayClient.emitEvent(
          ChatTurnEvent(
            conversationId: 'trip',
            status: ChatTurnStatus.started,
            timestamp: now,
          ),
        );
        append('Tokyo');
        await settleLiveStreams(tester);
        await tester.enterText(input, '旅 · draft');
        await tester.pump();
        final reply = find.byKey(const ValueKey('streaming-reply'));
        final mainReply = tester.element(reply);
        final mainChat = tester.element(find.byType(ConversationScreen));
        await event(tester, 'visibility', true);
        await event(tester, 'select', 'other');
        await event(tester, 'select', 'trip');
        await settleLiveStreams(tester);
        final bubbleReply = tester.element(reply);
        var hiddenBuilds = 0;
        var visibleBuilds = 0;
        final previous = debugOnRebuildDirtyWidget;
        debugOnRebuildDirtyWidget = (element, builtOnce) {
          if (element == mainChat || element == mainReply) hiddenBuilds++;
          if (element == bubbleReply) visibleBuilds++;
        };
        try {
          for (var i = 1; i <= 12; i++) {
            append(' $i');
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 16));
          }
        } finally {
          debugOnRebuildDirtyWidget = previous;
        }
        expect(visibleBuilds, 12);
        expect(hiddenBuilds, 0);
        expect(find.textContaining('11 12'), findsOneWidget);
        await event(tester, 'visibility', false);
        expect(tester.element(reply), mainReply);
        expect(find.textContaining('11 12'), findsOneWidget);
        expect(find.text('旅 · draft'), findsOneWidget);
      },
    );

    testWidgets('should not rebuild an open bubble for every part of a '
        'thought', (tester) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');
      final now = stack.clock.now();
      stack.gatewayClient
        ..emitEvent(
          ChatTurnEvent(
            conversationId: 'trip',
            status: ChatTurnStatus.started,
            timestamp: now,
          ),
        )
        ..emitEvent(
          ChatStepEvent(
            conversationId: 'trip',
            step: ActivityStep(
              stepId: 'thought',
              kind: ActivityStepKind.thought,
              status: ActivityStepStatus.running,
              timestamp: now,
              text: 'Compare',
            ),
          ),
        );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Thinking'), findsOneWidget);

      final rebuilt = <Type>[];
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, _) =>
          rebuilt.add(element.widget.runtimeType);
      try {
        for (var i = 0; i < 12; i++) {
          stack.gatewayClient.emitEvent(
            ChatStepDeltaEvent(
              conversationId: 'trip',
              stepId: 'thought',
              delta: ' $i',
            ),
          );
          await tester.pump();
        }
      } finally {
        debugOnRebuildDirtyWidget = previous;
      }

      expect(rebuilt, isNot(contains(BubbleLayer)));
      expect(rebuilt, isNot(contains(ConversationScreen)));
    });

    testWidgets('should restore a prompt received behind another bubble', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      stack.controller.openConversation('trip');
      await settleLiveStreams(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'other');
      stack.gatewayClient.emitEvent(
        ChatPromptEvent(
          ChatActivePrompt(
            promptId: 'clarify:city',
            conversationId: 'trip',
            kind: ChatPromptKind.question,
            timestamp: stack.clock.now(),
            question: ChatQuestionPrompt(question: 'Which city?'),
          ),
        ),
      );
      await settleLiveStreams(tester, settleAnimations: false);
      expect(find.text('Which city?', skipOffstage: false), findsNothing);
      expect(stack.controller.isConversationUnread('trip'), isTrue);
      await event(tester, 'visibility', false);
      expect(find.text('Which city?'), findsOneWidget);
      expect(stack.controller.isConversationUnread('trip'), isFalse);
    });
    testWidgets('should keep bubble drafts when the relay is down', (
      tester,
    ) async {
      stack.gatewayClient.connectError = const ChatGatewayUnavailableException(
        'relay offline',
        reason: ChatUnreachableReason.relay,
      );
      await launch(tester);
      await event(tester, 'visibility', true);
      stack.clock.advance(const Duration(seconds: 6));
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
    testWidgets(
      'should switch streaming between the expanded bubble and main chat',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        await launch(tester);
        stack.controller.openConversation('main');
        await settleLiveStreams(tester);
        expect(stack.gatewayClient.visibleConversation, 'main');
        await event(tester, 'visibility', true);
        expect(stack.gatewayClient.visibleConversation, isNull);
        await event(tester, 'select', 'trip');
        expect(stack.gatewayClient.visibleConversation, 'trip');
        await event(tester, 'select', 'train');
        expect(stack.gatewayClient.visibleConversation, 'train');
        await event(tester, 'select', '');
        expect(stack.gatewayClient.visibleConversation, isNull);
        await event(tester, 'visibility', false);
        expect(stack.gatewayClient.visibleConversation, 'main');
      },
    );

    testWidgets('should keep a reply draft until its bubble closes', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');
      await tester.enterText(input, 'Follow up');
      await tester.pump();
      expect(find.bySemanticsLabel('Expand thread'), findsNothing);
      await event(tester, 'close', 'other');
      expect(find.text('Follow up'), findsOneWidget);
      await event(tester, 'close', 'trip');
      expect(find.text('Conversations'), findsOneWidget);
      expect(input, findsNothing);
    });
    testWidgets(
      'should keep the bubble color when a collapsed chat receives its emoji',
      (tester) async {
        final now = stack.clock.now();
        stack.gatewayClient.syncedConversations = [
          ChatConversationSummary(
            conversationId: 'trip',
            title: 'Tokyo trip',
            titleSource: ChatConversationTitleSource.user,
            latestMessageId: 1,
            lastReadMessageId: 1,
            createdAt: now,
            updatedAt: now,
          ),
        ];
        await launch(tester);
        await event(tester, 'visibility', true);
        final color = conversationColorFor('trip').toARGB32();
        expect(find.text('💬'), findsNothing);
        await tester.tap(find.text('Tokyo trip'));
        await settleLiveStreams(tester);
        await event(tester, 'visibility', false);
        expect(threads, [
          {'id': 'trip', 'title': 'Tokyo trip', 'emoji': '💬', 'color': color},
        ]);

        stack.gatewayClient.emitEvent(
          ChatConversationEvent(
            conversationId: 'trip',
            action: ChatConversationAction.updated,
            timestamp: now,
            emoji: '👩🏽‍🚀',
          ),
        );
        await settleLiveStreams(tester);

        expect(threads, [
          {
            'id': 'trip',
            'title': 'Tokyo trip',
            'emoji': '👩🏽‍🚀',
            'color': color,
          },
        ]);
      },
    );

    testWidgets('should front and reopen the last chat with its draft', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');
      await event(tester, 'select', 'other');
      await event(tester, 'select', 'trip');
      await tester.enterText(input, 'Next stop?');
      await tester.pump();
      await event(tester, 'select', 'trip');
      expect(bubbles.expanded, isFalse);
      expect(selected, 'trip');
      expect(find.text('Next stop?'), findsNothing);
      await event(tester, 'visibility', true, firstFrameOnly: true);
      expect(selected, 'trip');
      expect(find.text('Next stop?').hitTestable(), findsOneWidget);
      expect(stack.controller.activeConversationId, isNull);
    });
    testWidgets('should remember an explicit return to Conversations', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');
      await event(tester, 'select', '');
      expect(find.text('Conversations'), findsOneWidget);
      await event(tester, 'select', '');
      expect(bubbles.expanded, isFalse);
      expect(selected, '');
      await event(tester, 'visibility', true);
      expect(find.text('Conversations'), findsOneWidget);
    });
    testWidgets('should forget a chat removed while collapsed', (tester) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');
      await event(tester, 'visibility', false);
      await event(tester, 'close', 'trip');
      expect(selected, '');
      await event(tester, 'visibility', true);
      expect(find.text('Conversations'), findsOneWidget);
    });

    void receiveReply(int id, {String conversationId = 'trip'}) {
      stack.gatewayClient.emitEvent(
        ChatIncomingMessageEvent(
          IncomingChatMessage(
            conversationId: conversationId,
            serverMessageId: id,
            role: ChatMessageRole.assistant,
            content: 'Arrived $id',
            createdAt: stack.clock.now(),
          ),
          eventId: 'reply-$id',
        ),
      );
    }

    testWidgets(
      'should clear pending pushes only after sync even if no chat changed',
      (tester) async {
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        final pending = stack.gatewayClient.pendingSync =
            Completer<ChatSyncSnapshot>();
        await launch(tester);
        await event(tester, 'visibility', true);
        expect(stack.gatewayClient.syncCount, 1);
        expect(synced, isFalse);

        pending.complete(ChatSyncSnapshot(conversations: const []));
        await settleLiveStreams(tester);

        expect(synced, isTrue);
        expect(unreadFrames.last, isEmpty);
      },
    );

    testWidgets('should accept background pushes again until resumed', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      expect(synced, isTrue);

      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.idle();
      final paused = synced;
      tester.binding
        ..handleAppLifecycleStateChanged(AppLifecycleState.hidden)
        ..handleAppLifecycleStateChanged(AppLifecycleState.inactive)
        ..handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settleLiveStreams(tester);

      expect((paused, synced), (false, true));
    });

    testWidgets('should remove the final badge when another phone reads', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      await event(tester, 'visibility', true);
      receiveReply(9);
      await settleLiveStreams(tester);
      expect(unreadFrames.last, ['trip']);

      stack.gatewayClient.emitEvent(
        const ChatConversationReadEvent(conversationId: 'trip', throughId: 9),
      );
      await settleLiveStreams(tester);

      expect(synced, isTrue);
      expect(unreadFrames.last, isEmpty);
      expect(stack.gatewayClient.conversationReads, isEmpty);
    });

    testWidgets('should never badge a reply being read in a bubble', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');

      receiveReply(1);
      await settleLiveStreams(tester);

      expect(find.text('Arrived 1'), findsOneWidget);
      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'trip', throughId: 1),
      ]);
      expect(unreadFrames, everyElement(isEmpty));
      expect(unreadThreads, isEmpty);
    });

    testWidgets('should keep the badge steady when another chat is unread', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      await event(tester, 'visibility', true);
      await event(tester, 'select', 'trip');
      unreadFrames.clear();
      receiveReply(1, conversationId: 'other');
      await settleLiveStreams(tester);
      expect(unreadFrames.last, ['other']);

      receiveReply(2);
      await settleLiveStreams(tester);

      expect(find.text('Arrived 2'), findsOneWidget);
      expect(unreadFrames, everyElement(equals(['other'])));
      expect(unreadThreads, isNot(contains('trip')));
    });

    testWidgets('should show banners only while bubbles are collapsed', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await launch(tester);
      final banner = find.byType(InAppBanner);
      receiveReply(1);
      await settleLiveStreams(tester);
      expect(banner, findsOneWidget);

      await event(tester, 'visibility', true);
      expect(banner, findsNothing);
      receiveReply(2);
      await settleLiveStreams(tester);
      expect(banner, findsNothing);

      await event(tester, 'select', 'other');
      receiveReply(3);
      await settleLiveStreams(tester);
      expect(banner, findsNothing);
      expect(unreadFrames.last, ['trip']);
      expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
      expect(stack.gatewayClient.conversationReads, isEmpty);

      await event(tester, 'visibility', false);
      expect(banner, findsNothing);
      receiveReply(4);
      await settleLiveStreams(tester);
      expect(banner, findsOneWidget);
    });

    testWidgets('should update a paused bubble before the next frame', (
      tester,
    ) async {
      await launch(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      addTearDown(
        () => tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        ),
      );
      receiveReply(7);
      await tester.idle();
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.idle();
      expect(unreadFrames.last, ['trip']);
      expect(stack.gatewayClient.acknowledgedEventIds, isEmpty);
    });
    testWidgets('should keep Conversations on screen until a tapped chat has '
        'loaded its messages', (tester) async {
      await launch(tester);
      receiveReply(4);
      await settleLiveStreams(tester);
      await event(tester, 'visibility', true);

      await event(tester, 'select', 'trip', firstFrameOnly: true);

      expect(find.text('Conversations'), findsOneWidget);
      expect(find.byType(ConversationScreen), findsNothing);
      await settleLiveStreams(tester);
      expect(find.text('Arrived 4'), findsOneWidget);
    });
    Completer<void> holdDatabaseReads() {
      final release = Completer<void>();
      unawaited(stack.db.transaction(() => release.future));
      return release;
    }

    testWidgets('should open only the last of two chats tapped in a row', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      final release = holdDatabaseReads();

      await event(tester, 'select', 'trip', firstFrameOnly: true);
      await event(tester, 'select', 'other', firstFrameOnly: true);
      release.complete();
      await settleLiveStreams(tester);

      expect(selected, 'other');
      expect(threads, [
        {
          'id': 'other',
          'title': 'New conversation',
          'emoji': '💬',
          'color': conversationColorFor('other').toARGB32(),
        },
      ]);
    });
    testWidgets('should stay on a new conversation started while a chat '
        'loads', (tester) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      final release = holdDatabaseReads();

      await event(tester, 'select', 'trip', firstFrameOnly: true);
      await event(tester, 'select', null, firstFrameOnly: true);
      release.complete();
      await settleLiveStreams(tester);

      expect(find.text('Ask anything'), findsOneWidget);
      expect(find.byType(ConversationScreen), findsNothing);
      expect(threads, isEmpty);
    });
    testWidgets('should name the open chat as the bubble that collapses', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);

      await event(tester, 'select', 'trip');

      expect(collapseTarget, 'trip');
    });
    testWidgets('should name the launcher as the bubble that collapses the '
        'conversation list', (tester) async {
      await launch(tester);

      await event(tester, 'visibility', true);

      expect(collapseTarget, '');
    });
    testWidgets('should name no collapsing bubble for a new conversation', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);

      await event(tester, 'select', null);

      expect(collapseTarget, isNull);
    });
    testWidgets('should name no collapsing bubble for the Inbox', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);

      await tester.tap(find.byKey(const ValueKey('inbox-row')));
      await settleLiveStreams(tester);

      expect(collapseTarget, isNull);
    });
    testWidgets('should open the shared Inbox through the switcher', (
      tester,
    ) async {
      await launch(tester);
      await event(tester, 'visibility', true);
      await tester.tap(find.byKey(const ValueKey('inbox-row')));
      await settleLiveStreams(tester);
      expect(find.text('No messages from Hermes yet'), findsOneWidget);
      await event(tester, 'select', '');
      expect(find.text('Conversations'), findsOneWidget);
      await event(tester, 'select', null);
      expect(input, findsOneWidget);
    });
  });
}

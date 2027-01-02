import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/last_assistant_view.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/assistant/presentation/auto_dismiss_controller.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../live/domain/fake_timers.dart';
import '../../support/android_control_fakes.dart';
import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/live_fakes.dart';

const OrbPlace _seat = (centerX: 540.0, centerY: 1900.0, diameter: 136.5);
final _photo = OutgoingAttachment(
  name: 'tram.png',
  mimeType: 'image/png',
  bytes: Uint8List.fromList([1, 2, 3]),
);

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late MemoryAssistantPreferencesRepository preferences;
  late AssistantController assistant;
  late AppearanceController appearance;
  late MemoryChatShelfRepository shelved;
  late ChatShelf shelf;
  late AutoDismissController autoDismiss;
  late FakeTimers timers;
  late MemoryAssistantViewRepository views;
  late int lastMessageId;
  late bool paired;

  Future<void> connect() => stack.service.connect(testGatewayTarget());

  Future<void> startAssistant() async {
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      preferences: preferences,
      isPaired: () => paired,
      shelf: shelf,
      lastView: await LastAssistantView.load(views),
      appearance: appearance,
      androidControl: (
        platform: FakeAndroidControl(),
        preferences: MemoryAndroidControlPreferencesRepository(),
      ),
      live: await idleLive(platform, stack.service),
      callKinds: CallKind.values,
      autoDismiss: autoDismiss,
      startTimer: timers.start,
    )..layout(reachesBottomEdge: true, seat: _seat);
    await assistant.initialize();
  }

  Future<void> restartAssistant() async {
    assistant.dispose();
    await startAssistant();
  }

  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    preferences = MemoryAssistantPreferencesRepository();
    lastMessageId = 0;
    paired = true;
    shelved = MemoryChatShelfRepository();
    shelf = await ChatShelf.load(shelved, now: stack.clock.now);
    autoDismiss = await memoryAutoDismiss();
    timers = FakeTimers();
    views = MemoryAssistantViewRepository();
    appearance = AppearanceController(repository: MemoryAppearanceRepository());
    await startAssistant();
    addTearDown(() async {
      assistant.dispose();
      await pumpEventQueue();
    });
    await connect();
    await pumpEventQueue();
  });

  Future<void> android(AssistantEvent event) async {
    platform.emit(event);
    await pumpEventQueue();
  }

  Future<void> open({bool resume = false, String? chat}) =>
      android(AssistantOpened(resume: resume, conversationId: chat));
  Future<void> close() => android(const AssistantClosed());

  Future<void> send(String text) async {
    unawaited(assistant.submit(text));
    await pumpEventQueue();
  }

  Future<void> pressStop() async {
    unawaited(assistant.stopWork());
    await pumpEventQueue();
  }

  Future<void> hermes(ChatGatewayEvent event) async {
    stack.gatewayClient.emitEvent(event);
    await pumpEventQueue();
  }

  /// A turn without a [question] is one Hermes started on its own.
  Future<void> turn(ChatTurnStatus status, {String? question}) => hermes(
    ChatTurnEvent(
      conversationId: stack.gatewayClient.sentMessages.last.conversationId,
      status: status,
      clientMessageId: question,
    ),
  );

  Future<void> holdMessage({required bool isQueued}) {
    final sent = stack.gatewayClient.sentMessages.last;
    return hermes(
      ChatPendingMessageEvent(
        PendingChatMessage(
          conversationId: sent.conversationId,
          clientMessageId: sent.clientMessageId,
          text: sent.text,
          isQueued: isQueued,
        ),
      ),
    );
  }

  Future<void> recordMessage() {
    final sent = stack.gatewayClient.sentMessages.last;
    return hermes(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: sent.conversationId,
          serverMessageId: ++lastMessageId,
          clientMessageId: sent.clientMessageId,
          role: ChatMessageRole.user,
          content: sent.text,
          createdAt: stack.clock.now(),
        ),
      ),
    );
  }

  Future<void> startTurn() async {
    await recordMessage();
    await turn(
      ChatTurnStatus.started,
      question: stack.gatewayClient.sentMessages.last.clientMessageId,
    );
  }

  Future<void> say(String text) => hermes(
    ChatIncomingMessageEvent(
      IncomingChatMessage(
        conversationId: stack.gatewayClient.sentMessages.last.conversationId,
        serverMessageId: ++lastMessageId,
        role: ChatMessageRole.assistant,
        content: text,
        createdAt: stack.clock.now(),
      ),
    ),
  );

  Future<void> finishTurn(String reply) async {
    await say(reply);
    await turn(ChatTurnStatus.finished);
  }

  Future<void> ask(String text) async {
    await open();
    assistant.startNewChat();
    await send(text);
    await startTurn();
  }

  List<String> sentTexts() => [
    for (final message in stack.gatewayClient.sentMessages) message.text,
  ];

  Future<void> prompt(ChatPromptContent content) => hermes(
    ChatPromptEvent(
      ChatActivePrompt(
        promptId: 'prompt:1',
        conversationId: stack.gatewayClient.sentMessages.last.conversationId,
        timestamp: stack.clock.now(),
        content: content,
      ),
    ),
  );

  Future<void> askPermission() =>
      prompt(ChatApprovalPrompt(command: 'rm x', actions: const []));

  group('Opening the assistant', () {
    test('should start with a new chat', () async {
      await open();

      expect(assistant.isOpen, isTrue);
      expect(assistant.place, AssistantPlace.chat);
      expect(assistant.isNewChat, isTrue);
    });

    test(
      'should keep the bubble for an earlier chat beside a new one',
      () async {
        await ask('First question');
        assistant.startNewChat();
        await pumpEventQueue();
        expect(assistant.isNewChat, isTrue);
        expect(platform.renders.last, (
          mood: AssistantMood.resting,
          appearance: AppearanceMode.auto,
          reachesBottomEdge: true,
          title: 'First question',
          keepsBubble: true,
          seat: _seat,
          live: null,
          isChatOn: false,
          approval: null,
        ));
      },
    );

    test('should return to a reply', () async {
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');
      await open(resume: true, chat: 'conv-1');
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.chat.activeConversationId, 'conv-1');
      expect(stack.gatewayClient.conversationReads, [
        (conversationId: 'conv-1', throughId: 2),
      ]);
    });

    test('should open the Inbox and return to the chat afterwards', () async {
      await ask('Which stop?');
      await close();
      await open(resume: true, chat: inboxConversationId);
      expect(assistant.place, AssistantPlace.inbox);
      expect(assistant.chat.activeConversationId, 'conv-1');

      await close();
      await open(resume: true, chat: 'conv-1');
      expect(assistant.place, AssistantPlace.chat);
    });

    test('should keep an unfinished send out of a new chat opened right after '
        'it', () async {
      await open();
      unawaited(assistant.submit('Old question'));
      assistant.startNewChat();
      await pumpEventQueue();
      expect(sentTexts(), ['Old question']);
      expect(assistant.chat.activeConversationId, isNull);
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.chat.page.draft, isEmpty);
    });

    test('should send a follow-up to the old chat after moving on to a new '
        'one', () async {
      await ask('First');
      unawaited(assistant.submit('Follow-up'));
      assistant.startNewChat();
      await pumpEventQueue();
      final sent = stack.gatewayClient.sentMessages.last;
      expect((sent.conversationId, sent.text), ('conv-1', 'Follow-up'));
      expect(assistant.chat.activeConversationId, isNull);
    });

    test('should not redraw the sheet for every part of a thought', () async {
      await ask('Which stop?');
      await hermes(
        const ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'thought',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.running,
            text: 'The tram',
          ),
        ),
      );
      var redraws = 0;
      assistant.addListener(() => redraws++);

      for (var i = 0; i < 20; i++) {
        await hermes(
          ChatStepDeltaEvent(
            conversationId: 'conv-1',
            stepId: 'thought',
            delta: ' 🚋$i',
          ),
        );
      }

      expect(redraws, 0);
      final steps = assistant.chat.activeLiveActivitySteps!.value;
      expect(steps.single.text, endsWith(' 🚋19'));
    });

    test('should redraw the bubble only when its look changes', () async {
      await ask('Which stop?');
      await close();
      platform.renders.clear();
      assistant
        ..layout(reachesBottomEdge: true, seat: _seat)
        ..layout(reachesBottomEdge: false, seat: _seat)
        ..layout(reachesBottomEdge: false, seat: null);
      expect(
        [
          for (final render in platform.renders)
            (render.reachesBottomEdge, render.seat),
        ],
        [(false, _seat), (false, null)],
      );
    });

    test('should recolor the bubble as soon as the colors change', () async {
      await appearance.setMode(AppearanceMode.dark);

      expect(platform.renders.last.appearance, AppearanceMode.dark);
    });

    test('should show the work and the title of an earlier chat', () async {
      await ask('First');
      await open();
      assistant.openConversation('conv-1');
      await pumpEventQueue();
      expect(assistant.mood, AssistantMood.working);
      expect(platform.renders.last.title, 'First');
      await finishTurn('Late answer');
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should survive two gestures in a row', () async {
      platform
        ..emit(const AssistantOpened(resume: false))
        ..emit(const AssistantOpened(resume: false));
      await pumpEventQueue();
      expect(assistant.openings, 1);
      await send('Hello');
      expect(sentTexts(), ['Hello']);
    });
  });

  group('Opening the assistant again', () {
    AssistantView view() => (
      place: assistant.place,
      conversationId: assistant.chat.activeConversationId,
    );

    for (final (opener, resume) in [
      ('the power button', false),
      ('the bubble', true),
    ]) {
      group('with $opener', () {
        test('should show the chat that was open', () async {
          await open();
          assistant
            ..openConversation('trip')
            ..openConversation('lunch')
            ..openConversation('trip');
          await close();
          await open(resume: resume);

          expect(view(), (place: AssistantPlace.chat, conversationId: 'trip'));
        });

        test('should show a new chat if that was open', () async {
          await open();
          assistant
            ..openConversation('trip')
            ..startNewChat();
          await close();
          await open(resume: resume);

          expect(view(), newChatView);
        });

        for (final place in [AssistantPlace.allChats, AssistantPlace.inbox]) {
          test('should show ${place.name} if that was open', () async {
            await open();
            assistant
              ..openConversation('trip')
              ..showPlace(place);
            await close();
            await open(resume: resume);

            expect(assistant.place, place);
          });
        }
      });
    }

    for (final (name, show, expected) in [
      (
        'the chat',
        () => assistant.openConversation('trip'),
        (place: AssistantPlace.chat, conversationId: 'trip'),
      ),
      ('the new chat', () => assistant.startNewChat(), newChatView),
      (
        'all chats',
        () => assistant.showPlace(AssistantPlace.allChats),
        (place: AssistantPlace.allChats, conversationId: null),
      ),
      (
        'the Inbox',
        () => assistant.showPlace(AssistantPlace.inbox),
        (place: AssistantPlace.inbox, conversationId: null),
      ),
    ]) {
      test('should show $name after a restart', () async {
        await open();
        assistant.openConversation('lunch');
        show();
        await close();
        await restartAssistant();
        expect(views.stored, expected);
        await open();

        expect(assistant.place, expected.place);
        expect(
          assistant.isNewChat,
          expected != (place: AssistantPlace.chat, conversationId: 'trip'),
        );
      });
    }

    test('should show the chat of a message that was sent just before '
        'closing', () async {
      await open();
      unawaited(assistant.submit('Which stop?'));
      platform.emit(const AssistantClosed());
      await pumpEventQueue();
      await restartAssistant();
      await open();

      expect(view(), (place: AssistantPlace.chat, conversationId: 'conv-1'));
    });

    for (final (name, thread, expected) in <(String, String?, AssistantView)>[
      (
        'the chat of a card from the Inbox',
        'trip',
        (place: AssistantPlace.chat, conversationId: 'trip'),
      ),
      (
        'the Inbox instead of a card without a chat',
        null,
        (place: AssistantPlace.inbox, conversationId: null),
      ),
    ]) {
      test('should show $name after a restart', () async {
        final card = InboxCard(
          cardId: 3,
          title: 'Trip',
          content: 'Pack today',
          createdAt: stack.clock.now(),
          isRead: false,
          conversationId: thread,
        );
        await hermes(ChatInboxEvent(card: card));
        await open();
        assistant.openInboxCard(card);
        await pumpEventQueue();
        expect(assistant.chat.activeInboxCard, isNotNull);
        await close();
        await restartAssistant();
        await open();

        expect(view(), expected);
      });
    }

    for (final (name, show) in [
      ('a chat', () => assistant.openConversation('trip')),
      ('the list', () => assistant.showPlace(AssistantPlace.allChats)),
    ]) {
      test('should show a new chat instead of $name when it starts '
          'over', () async {
        await open();
        show();
        await close();
        await android(const AssistantOpened(resume: false, startsOver: true));

        expect(view(), newChatView);
        expect(views.stored, newChatView);
      });
    }

    test('should start over after a restart', () async {
      await open();
      assistant.openConversation('trip');
      await close();
      await restartAssistant();
      await android(const AssistantOpened(resume: false, startsOver: true));

      expect(view(), newChatView);
      expect(shelf.ids, ['trip']);
    });

    test('should show a new chat once the last one was deleted', () async {
      await stack.db.saveConversation(
        Conversation(id: 'trip', updatedAt: stack.clock.now()),
      );
      await open();
      assistant.openConversation('trip');
      await close();
      await restartAssistant();
      await stack.service.deleteConversation('trip');
      await pumpEventQueue();
      await open();

      expect(view(), newChatView);
    });

    test('should show a new chat once unpaired', () async {
      await open();
      assistant
        ..openConversation('trip')
        ..unpair();

      expect(views.stored, newChatView);
    });

    test('should show the chat with news and then stay there', () async {
      await open();
      assistant.showPlace(AssistantPlace.allChats);
      await close();
      await open(resume: true, chat: 'trip');
      await close();
      await open();

      expect(view(), (place: AssistantPlace.chat, conversationId: 'trip'));
    });

    test('should change nothing while the assistant is open', () async {
      await open();
      assistant.openConversation('trip');
      final chat = assistant.chat;
      await open();

      expect(assistant.chat, same(chat));
    });
  });

  group('The chat behind the bubble', () {
    test('should be the one Android names', () async {
      await ask('First');
      await finishTurn('Yes');
      final first = assistant.chat.activeConversationId!;
      await ask('Second');
      await close();

      await open(resume: true, chat: first);

      expect(assistant.chat.activeConversationId, first);
    });

    test('should stay the last one after an unused new chat', () async {
      await ask('Which stop?');
      final id = assistant.chat.activeConversationId;
      assistant.startNewChat();
      expect(assistant.mood, AssistantMood.resting);
      await close();

      expect(assistant.lastConversationId, id);
      expect(platform.renders.last.title, 'Which stop?');
      expect(platform.renders.last.mood, AssistantMood.working);
      expect(assistant.needsConnection, isTrue);

      await finishTurn('Portas do Sol');
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should be the one Hermes works in while another waits for an '
        'answer', () async {
      await ask('Which stop?');
      final first = stack.gatewayClient.sentMessages.last.conversationId;
      await ask('Clean up');
      await askPermission();
      final second = assistant.chat.activeConversationId;
      expect(assistant.mood, AssistantMood.resting);

      await close();

      expect(platform.renders.last.mood, AssistantMood.working);
      expect(platform.renders.last.title, 'Which stop?');
      expect(assistant.lastConversationId, second);

      await hermes(
        ChatTurnEvent(conversationId: first, status: ChatTurnStatus.finished),
      );
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(platform.renders.last.title, 'Clean up');
    });

    test('should not be one that was dismissed', () async {
      await ask('Which stop?');
      await finishTurn('Portas do Sol');
      await close();
      await android(const AssistantDismissed());

      expect(platform.renders.last.title, isNull);
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should be the newest of all until one was used here', () async {
      expect(assistant.lastConversationId, isNull);
      for (final (index, id) in ['older', 'newest', 'old'].indexed) {
        await stack.db.saveConversation(
          Conversation(
            id: id,
            updatedAt: stack.clock.now().add(Duration(hours: index % 2)),
          ),
        );
      }
      await pumpEventQueue();

      expect(assistant.lastConversationId, 'newest');
      expect(assistant.needsConnection, isFalse);
      expect(platform.renders.last.title, isNull);
    });

    test('should be an unsent one before any other', () async {
      await ask('Which stop?');
      assistant
        ..startNewChat()
        ..chat.page.draft = 'And the way back?';
      await close();
      await finishTurn('Portas do Sol');
      expect(assistant.lastConversationId, isNull);

      await open(resume: true);
      expect(assistant.chat.page.draft, 'And the way back?');
    });
  });

  group('The row of chats', () {
    Future<void> askAndClose(String text) async {
      await ask(text);
      await finishTurn('Portas do Sol');
      await close();
    }

    Future<void> startOver() =>
        android(const AssistantOpened(resume: false, startsOver: true));

    test('should be kept while the bubble was on the screen', () async {
      await askAndClose('Which stop?');
      await open(resume: true);
      await close();
      await open();

      expect(shelf.ids, ['conv-1']);
    });

    test('should be kept beside the new chat when the assistant starts '
        'over', () async {
      await askAndClose('Which stop?');
      await startOver();

      expect(shelf.ids, ['conv-1']);
      expect(assistant.isNewChat, isTrue);
    });

    test('should be empty once the assistant is dismissed', () async {
      await askAndClose('Which stop?');
      await android(const AssistantDismissed());

      expect(shelf.ids, isEmpty);
      expect(assistant.isNewChat, isTrue);
      expect(assistant.lastConversationId, isNull);
    });

    test('should leave its chats among all chats when the assistant is '
        'dismissed', () async {
      await askAndClose('Which stop?');
      await android(const AssistantDismissed());

      expect(assistant.chat.conversations.map((chat) => chat.id), ['conv-1']);
    });

    test('should fill again with the chats opened since', () async {
      await askAndClose('Which stop?');
      await android(const AssistantDismissed());
      await startOver();
      assistant.openConversation('conv-1');
      await close();
      await open(resume: true);

      expect(shelf.ids, ['conv-1']);
      expect(assistant.chat.activeConversationId, 'conv-1');
    });

    test(
      'should stay empty when Hermes finishes an earlier question',
      () async {
        await ask('Which stop?');
        await close();
        await android(const AssistantDismissed());
        await finishTurn('Portas do Sol');

        expect(shelf.ids, isEmpty);
      },
    );
  });

  group('The bubble after closing the assistant', () {
    bool stays() {
      final last = platform.renders.last;
      return last.title != null && last.keepsBubble;
    }

    Future<void> askAndClose(String text) async {
      await ask(text);
      await finishTurn('Portas do Sol');
      await close();
    }

    test('should stay after a question in a new chat', () async {
      await askAndClose('Which stop?');

      expect(stays(), isTrue);
    });

    test('should stay when closed right after sending', () async {
      await open();
      unawaited(assistant.submit('Which stop?'));
      platform.emit(const AssistantClosed());
      await pumpEventQueue();

      expect(stays(), isTrue);
    });

    test('should leave when nothing was asked', () async {
      await askAndClose('Which stop?');
      await open();
      expect(stays(), isFalse);
      await close();

      expect(stays(), isFalse);
    });

    test('should leave when an earlier chat was only looked at', () async {
      await askAndClose('Which stop?');
      await open();
      assistant.openConversation('conv-1');
      await close();

      expect(stays(), isFalse);
    });

    test('should stay when a chat from outside the row was opened', () async {
      await askAndClose('Which stop?');
      shelf.remove('conv-1');
      await open();
      assistant.openConversation('conv-1');
      await close();

      expect(stays(), isTrue);
    });

    test('should leave again the next time that nothing was asked', () async {
      await askAndClose('Which stop?');
      shelf.remove('conv-1');
      await open();
      assistant.openConversation('conv-1');
      await close();
      await open();
      await close();

      expect(stays(), isFalse);
    });

    test('should leave when a message was typed but not sent', () async {
      await askAndClose('Which stop?');
      await open();
      assistant.chat.page.draft = 'And the way back?';
      await close();

      expect(stays(), isFalse);
      await open();
      expect(assistant.chat.page.draft, 'And the way back?');
    });

    test('should stay after a question in an earlier chat', () async {
      await askAndClose('Which stop?');
      await open();
      assistant.openConversation('conv-1');
      await pumpEventQueue();
      await send('And the way back?');
      await close();

      expect(stays(), isTrue);
    });

    test('should stay when it was tapped only to read a reply', () async {
      await askAndClose('Which stop?');
      await open(resume: true, chat: 'conv-1');
      await close();

      expect(stays(), isTrue);
    });

    test('should leave while Hermes finishes an earlier question', () async {
      await ask('Which stop?');
      await close();
      await open();
      await close();

      expect(stays(), isFalse);
      expect(platform.renders.last.title, 'Which stop?');
      expect(platform.renders.last.mood, AssistantMood.working);
      expect(assistant.needsConnection, isTrue);
    });

    test(
      'should not come back with the reply to an earlier question',
      () async {
        await ask('Which stop?');
        await close();
        await open();
        await close();
        await finishTurn('Portas do Sol');

        expect(stays(), isFalse);
        expect(platform.renders.last.mood, AssistantMood.resting);
      },
    );

    test('should not come back when a chat from elsewhere was working '
        'the next time', () async {
      await askAndClose('Which stop?');
      await open();
      assistant.openConversation('conv-1');
      await pumpEventQueue();
      await turn(ChatTurnStatus.started);
      await close();
      await open();
      await close();

      expect(stays(), isFalse);
    });
  });

  group('Without a paired gateway', () {
    test('should open the app instead of the sheet', () async {
      paired = false;
      await open();
      expect(platform.appOpenings, 1);
      expect(assistant.isOpen, isFalse);
      expect(assistant.openings, 0);
    });

    test('should forget the chat and leave the sheet once unpaired', () async {
      await ask('Which stop?');
      assistant.unpair();
      expect(assistant.chat.activeConversationId, isNull);
      expect(platform.renders.last.title, isNull);
      expect(platform.appOpenings, 1);
    });
  });

  group('Links', () {
    final link = Uri.parse('https://example.com/tram');

    test('should be opened by Android', () async {
      expect(await assistant.openLink(link), isTrue);
      expect(platform.links, [link]);
      platform.opensLinks = false;
      expect(await assistant.openLink(link), isFalse);
    });

    test('should count as unopened when Android refuses', () async {
      platform.failure = AssistantFailure.failed;
      expect(await assistant.openLink(link), isFalse);
    });
  });

  group('While Hermes works', () {
    test('should stop a turn that starts late', () async {
      final receipt = Completer<ChatSendReceipt>();
      stack.gatewayClient.onSendMessage = (_) => receipt.future;
      await open();
      await send('Wrong question');
      expect(assistant.mood, AssistantMood.working);
      await pressStop();
      expect(assistant.mood, AssistantMood.resting);
      expect(stack.gatewayClient.stopRequests, isEmpty);
      receipt.complete(ChatSendReceipt(deduplicated: false));
      await startTurn();
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
    });

    test('should stop only the turn that a follow-up joined', () async {
      await ask('First');
      await send('Second');
      await pressStop();
      await turn(ChatTurnStatus.stopped);
      expect(assistant.mood, AssistantMood.resting);

      await turn(ChatTurnStatus.started);
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
      expect(assistant.mood, AssistantMood.working);
    });

    group('should with a follow-up still on its way', () {
      late Completer<ChatSendReceipt> receipt;

      setUp(() async {
        await ask('First');
        receipt = Completer();
        stack.gatewayClient.onSendMessage = (_) => receipt.future;
        await send('Second');
        await pressStop();
        await turn(ChatTurnStatus.stopped);
        expect(stack.gatewayClient.stopRequests, ['conv-1']);
        expect(assistant.mood, AssistantMood.resting);
        expect(assistant.screenConversationId, isNull);
      });

      test('stop its turn too, and only that one', () async {
        receipt.complete(ChatSendReceipt(deduplicated: false));
        await startTurn();
        expect(stack.gatewayClient.stopRequests, ['conv-1', 'conv-1']);
        expect(assistant.mood, AssistantMood.resting);
        expect(assistant.screenConversationId, isNull);

        await turn(ChatTurnStatus.stopped);
        await turn(ChatTurnStatus.started);
        expect(stack.gatewayClient.stopRequests, ['conv-1', 'conv-1']);
        expect(assistant.mood, AssistantMood.working);
      });

      test('not stop what is asked afterwards', () async {
        receipt.complete(ChatSendReceipt(deduplicated: false));
        await send('Third');
        await startTurn();
        expect(stack.gatewayClient.stopRequests, ['conv-1']);
        expect(assistant.mood, AssistantMood.working);
      });
    });

    test('should wait for the turn of a message sent while the old one '
        'stops', () async {
      await ask('First');
      final stop = stack.gatewayClient.pendingStopCompleter = Completer();
      await pressStop();
      await send('Second');
      stop.complete(true);
      await turn(ChatTurnStatus.stopped);
      expect(assistant.mood, AssistantMood.working);

      await startTurn();
      await finishTurn('Second answer');
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should let the connection go after a stopped turn', () async {
      await ask('Long task');
      await pressStop();
      await turn(ChatTurnStatus.stopped);
      await close();
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException('Offline')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
      expect(assistant.needsConnection, isFalse);
    });

    test('should show work again when stopping fails', () async {
      await ask('Long task');
      stack.gatewayClient.stopError = const ChatGatewayUnavailableException(
        'Timed out',
      );
      await pressStop();
      expect(assistant.mood, AssistantMood.working);
    });

    test('should send a follow-up without stopping the turn', () async {
      await ask('First');
      await send('Second');
      expect(sentTexts(), ['First', 'Second']);
      expect(stack.gatewayClient.stopRequests, isEmpty);
      expect(assistant.mood, AssistantMood.working);

      await holdMessage(isQueued: false);
      expect(assistant.chat.activePendingMessages.single.text, 'Second');
      await recordMessage();
      await finishTurn('An answer to both');
      await close();
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    for (final (name, moveOn) in [
      ('with the sheet closed', () {}),
      ('after moving on to a new chat', () => assistant.startNewChat()),
    ]) {
      test('should wait for the answer to a queued follow-up $name', () async {
        await ask('First');
        await send('Second');
        await holdMessage(isQueued: true);
        moveOn();
        await close();
        await finishTurn('First answer');
        expect(assistant.needsConnection, isTrue);

        await startTurn();
        expect(assistant.mood, AssistantMood.working);
        await finishTurn('Second answer');
        expect(assistant.mood, AssistantMood.resting);
        expect(assistant.needsConnection, isFalse);
      });
    }

    test('should leave typed commands to Hermes', () async {
      await ask('First');
      await assistant.submit('/queue Second');
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });

    test('should rest while Hermes waits for an answer', () async {
      await ask('Clean up');
      await askPermission();
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isTrue);
    });
  });

  group('A message sent while Hermes waits', () {
    Future<void> askWhichCity() =>
        prompt(ChatQuestionPrompt(question: 'Which city?'));

    test('should answer an open question', () async {
      await ask('Plan a trip');
      await askWhichCity();
      expect(await assistant.submit('Lisboa'), isTrue);
      await pumpEventQueue();
      expect(stack.gatewayClient.promptResponses, [
        (
          promptId: 'prompt:1',
          conversationId: 'conv-1',
          response: const ChatFreeTextResponse('Lisboa'),
        ),
      ]);
      expect(stack.gatewayClient.stopRequests, isEmpty);
      expect(sentTexts(), ['Plan a trip']);
      expect(assistant.mood, AssistantMood.working);
      await finishTurn('Here is your trip');
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should become a draft when the answer does not arrive', () async {
      await ask('Plan a trip');
      await askWhichCity();
      stack.gatewayClient.respondError = const ChatGatewayUnavailableException(
        'Timed out',
      );
      await send('Lisboa');
      expect(assistant.chat.page.draft, 'Lisboa');
      expect(assistant.chat.activePrompt, isNotNull);
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });

    test('should become a draft with the others when several answers '
        'fail', () async {
      final answers = [Completer<void>(), Completer<void>()];
      stack.gatewayClient.onRespondToPrompt = (_) =>
          answers[stack.gatewayClient.promptResponses.length - 1].future;
      await ask('Plan a trip');
      await askWhichCity();
      await send('Lisboa');
      await send('Porto');
      for (final answer in answers) {
        answer.completeError(const ChatGatewayUnavailableException('Timeout'));
        await pumpEventQueue();
      }
      expect(assistant.chat.page.draft, 'Lisboa\nPorto');
      await finishTurn('Here is your trip');
      await close();
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    final withoutText = <String, Future<void> Function()>{
      'an approval': askPermission,
      'a question with several answers': () => prompt(
        ChatQuestionPrompt(
          question: 'Which cities?',
          choices: const [ChatPromptChoice(label: 'Lisboa')],
          multiSelect: true,
        ),
      ),
      'a picker': () =>
          prompt(ChatChoicePickerPrompt(title: 'Pick', choices: const [])),
    };
    for (final MapEntry(key: name, value: show) in withoutText.entries) {
      test('should become a draft for $name', () async {
        await ask('Plan a trip');
        await show();
        expect(await assistant.submit('Porto'), isFalse);
        expect(assistant.chat.page.draft, 'Porto');
        expect(assistant.mood, AssistantMood.resting);
        expect(assistant.chat.activePrompt, isNotNull);
        expect(sentTexts(), ['Plan a trip']);
        expect(stack.gatewayClient.promptResponses, isEmpty);
        expect(stack.gatewayClient.stopRequests, isEmpty);
      });
    }
  });

  group('The row of chats', () {
    test('should get a chat once it is opened', () async {
      await open();
      expect(shelf.ids, isEmpty);

      assistant
        ..openConversation('trip')
        ..openConversation('lunch')
        ..openConversation('trip');

      expect(shelf.ids, ['trip', 'lunch']);
    });

    test('should get the chat that the bubble opens', () async {
      await open(resume: true, chat: 'trip');

      expect(shelf.ids, ['trip']);
    });

    test('should get a new chat with its first message, also when the user '
        'moved on', () async {
      await open();
      unawaited(assistant.submit('Which stop?'));
      assistant.startNewChat();
      await pumpEventQueue();

      expect(shelf.ids, ['conv-1']);
    });

    test('should lose a closed chat', () async {
      await open();
      assistant
        ..openConversation('trip')
        ..openConversation('lunch')
        ..closeChat('trip');
      await pumpEventQueue();

      expect(shelf.ids, ['lunch']);
      expect(assistant.chat.activeConversationId, 'lunch');
    });

    test(
      'should lose the open chat, which makes place for a new one',
      () async {
        await open();
        assistant
          ..openConversation('trip')
          ..closeChat('trip');
        await pumpEventQueue();

        expect(shelf.ids, isEmpty);
        expect(assistant.isNewChat, isTrue);
      },
    );

    test('should leave the list open when a chat is closed there', () async {
      await open();
      assistant
        ..openConversation('trip')
        ..showPlace(AssistantPlace.allChats)
        ..closeChat('trip');

      expect(assistant.place, AssistantPlace.allChats);
      expect(shelf.ids, isEmpty);

      assistant.openConversation('trip');
      expect(assistant.place, AssistantPlace.chat);
      expect(shelf.ids, ['trip']);
    });

    test('should not get a closed chat back while its message is still being '
        'sent', () async {
      await open();
      assistant.openConversation('trip');
      unawaited(assistant.submit('Which stop?'));
      assistant.closeChat('trip');
      await pumpEventQueue();

      expect(stack.gatewayClient.sentMessages.single.conversationId, 'trip');
      expect(shelf.ids, isEmpty);
    });

    group('after closing chats and reopening from the bubble', () {
      Future<void> addChats(List<String> newestFirst) async {
        for (final (index, id) in newestFirst.indexed) {
          await stack.db.saveConversation(
            Conversation(
              id: id,
              updatedAt: stack.clock.now().subtract(Duration(hours: index)),
            ),
          );
        }
        await pumpEventQueue();
      }

      Future<void> reopen() async {
        await close();
        await open(resume: true);
      }

      test('should not get the chat back that was open', () async {
        await addChats(['trip', 'lunch', 'plants']);
        await open();
        assistant
          ..openConversation('plants')
          ..openConversation('lunch')
          ..openConversation('trip')
          ..closeChat('trip');
        await reopen();

        expect(shelf.ids, ['plants', 'lunch']);
        expect(assistant.isNewChat, isTrue);
      });

      test('should stay empty once all are closed', () async {
        await addChats(['trip', 'lunch', 'plants']);
        await open();
        assistant
          ..openConversation('lunch')
          ..openConversation('trip')
          ..closeChat('lunch')
          ..closeChat('trip');
        await reopen();

        expect(shelf.ids, isEmpty);
        expect(assistant.isNewChat, isTrue);
      });

      test('should not get a chat back that Hermes still works in', () async {
        await addChats(['trip', 'lunch']);
        await open();
        assistant
          ..openConversation('lunch')
          ..openConversation('trip');
        unawaited(assistant.submit('Which stop?'));
        await pumpEventQueue();
        await turn(ChatTurnStatus.started);
        assistant.closeChat('trip');
        await reopen();

        expect(shelf.ids, ['lunch']);
        expect(assistant.isNewChat, isTrue);
      });

      test('should not get a chat back that was closed from a list', () async {
        await addChats(['trip', 'lunch']);
        await open();
        assistant
          ..openConversation('trip')
          ..showPlace(AssistantPlace.allChats)
          ..closeChat('trip');
        await reopen();

        expect(shelf.ids, isEmpty);
        expect(assistant.place, AssistantPlace.allChats);
      });

      test('should get a chat back that has something new', () async {
        await addChats(['trip', 'lunch']);
        await open();
        assistant
          ..openConversation('trip')
          ..closeChat('trip');
        await close();
        await open(resume: true, chat: 'trip');

        expect(shelf.ids, ['trip']);
      });
    });
  });

  group('Idle chats', () {
    const limit = Duration(minutes: 5);
    const almost = Duration(minutes: 4, seconds: 59);
    const second = Duration(seconds: 1);

    Future<void> pass(Duration time) async {
      stack.clock.advance(time);
      timers.elapse(time);
      await pumpEventQueue();
    }

    Future<void> readElsewhere(String id) => hermes(
      ChatConversationReadEvent(conversationId: id, throughId: lastMessageId),
    );

    Future<void> leaveOpen(List<String> chats) async {
      await open(resume: true);
      chats.forEach(assistant.openConversation);
      await close();
    }

    test('should stay for good unless the user chose a time', () async {
      await leaveOpen(['trip', 'lunch']);

      await pass(const Duration(days: 30));

      expect(shelf.ids, ['trip', 'lunch']);
    });

    test('should leave the row once their time is up', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);

      await pass(almost);
      expect(shelf.ids, ['trip']);
      await pass(second);

      expect(shelf.ids, isEmpty);
    });

    test('should leave one by one', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip', 'lunch']);
      await pass(const Duration(minutes: 3));
      await open(resume: true, chat: 'trip');
      await close();

      await pass(const Duration(minutes: 2));
      expect(shelf.ids, ['trip']);
      await pass(const Duration(minutes: 3));

      expect(shelf.ids, isEmpty);
    });

    test('should not be looked at by opening the assistant with another '
        'chat', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);
      await pass(const Duration(minutes: 3));
      await android(const AssistantOpened(resume: false, startsOver: true));
      await close();

      await pass(const Duration(minutes: 2));

      expect(shelf.ids, isEmpty);
    });

    test('should not be deleted', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await finishTurn('Portas do Sol');
      await readElsewhere('conv-1');
      await close();

      await pass(limit);

      expect(shelf.ids, isEmpty);
      expect(assistant.chat.knowsConversation('conv-1'), isTrue);
    });

    test('should leave the bubble on the screen when the last one goes, and '
        'then open a new chat', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);

      await pass(limit);

      final frame = platform.renders.last;
      expect((frame.title, frame.keepsBubble), ('New conversation', true));
      expect(views.stored, newChatView);
      await open(resume: true);
      expect(assistant.isNewChat, isTrue);
      expect(shelf.ids, isEmpty);
      await close();
      expect(platform.renders.last.title, 'New conversation');
    });

    test('should still let the user empty the row and the bubble '
        'go', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);
      await pass(limit);
      await open(resume: true);
      assistant
        ..openConversation('lunch')
        ..closeChat('lunch');
      await close();

      expect(platform.renders.last.title, isNull);
    });

    test('should let the bubble go when a later chat is deleted', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);
      await pass(limit);
      await stack.db.saveConversation(
        Conversation(id: 'lunch', updatedAt: stack.clock.now()),
      );
      await leaveOpen(['lunch']);
      assistant.startNewChat();

      await stack.service.deleteConversation('lunch');
      await pumpEventQueue();
      await open(resume: true);

      expect(shelf.ids, isEmpty);
      expect(platform.renders.last.title, isNull);
    });

    test('should start over after a message', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);
      await pass(const Duration(minutes: 3));
      await stack.db.saveConversation(
        Conversation(
          id: 'trip',
          latestMessageId: 7,
          lastReadMessageId: 7,
          updatedAt: stack.clock.now(),
        ),
      );
      await pumpEventQueue();

      await pass(const Duration(minutes: 2));
      expect(shelf.ids, ['trip']);
      await pass(const Duration(minutes: 3));

      expect(shelf.ids, isEmpty);
    });

    test('should stay while they are unread', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');

      await pass(const Duration(days: 30));

      expect(shelf.ids, ['conv-1']);
    });

    test('should leave without the unread ones', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      assistant.openConversation('trip');
      await close();
      await finishTurn('Portas do Sol');

      await pass(limit);

      expect(shelf.ids, ['conv-1']);
    });

    test('should have all their time again once they are read in Apollo '
        'itself', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');
      await pass(limit);
      await pass(const Duration(minutes: 2));
      await stack.service.markRead('conv-1', lastMessageId);
      await pumpEventQueue();

      await pass(almost);
      expect(shelf.ids, ['conv-1']);
      await pass(second);

      expect(shelf.ids, isEmpty);
    });

    test('should have all their time again once they are read on another '
        'device', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');
      await pass(limit);
      await pass(const Duration(minutes: 2));
      await readElsewhere('conv-1');

      await pass(almost);
      expect(shelf.ids, ['conv-1']);
      await pass(second);

      expect(shelf.ids, isEmpty);
    });

    test('should stay when a shorter time is chosen while they are '
        'unread', () async {
      await autoDismiss.choose(const Duration(days: 1));
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');
      await pass(const Duration(hours: 1));

      await autoDismiss.choose(limit);

      expect(shelf.ids, ['conv-1']);
    });

    test('should stay when they are still unread after a restart and the '
        'assistant opens at once', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');
      stack.clock.advance(const Duration(hours: 1));

      shelf = await ChatShelf.load(shelved, now: stack.clock.now);
      await restartAssistant();
      await open(resume: true);

      expect(shelf.ids, ['conv-1']);
    });

    test('should stay while Hermes works', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await close();

      await pass(const Duration(hours: 1));
      expect(shelf.ids, ['conv-1']);
      await finishTurn('Portas do Sol');
      await readElsewhere('conv-1');
      await pass(limit);

      expect(shelf.ids, isEmpty);
    });

    test('should stay while Hermes works and the connection is lost', () async {
      await autoDismiss.choose(limit);
      await ask('Which stop?');
      await close();
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException('Offline')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();

      await pass(const Duration(hours: 1));
      expect(shelf.ids, ['conv-1']);
      stack.gatewayClient.connectError = null;
      await stack.service.reconnectNow();
      await pumpEventQueue();
      await pass(limit);

      expect(shelf.ids, isEmpty);
    });

    test('should stay while Hermes waits for an answer', () async {
      await autoDismiss.choose(limit);
      await ask('Clean up');
      await askPermission();
      await turn(ChatTurnStatus.finished);
      await close();

      await pass(const Duration(hours: 1));

      expect(shelf.ids, ['conv-1']);
    });

    test('should stay as long as the assistant is open', () async {
      await autoDismiss.choose(limit);
      await open(resume: true);
      assistant
        ..openConversation('trip')
        ..openConversation('lunch');

      await pass(const Duration(hours: 1));
      expect(shelf.ids, ['trip', 'lunch']);
      await close();

      expect(shelf.ids, ['lunch']);
      await pass(limit);
      expect(shelf.ids, isEmpty);
    });

    test('should be gone when the assistant opens after a sleep that held up '
        'the timers', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);

      stack.clock.advance(limit);
      await open(resume: true);

      expect(shelf.ids, isEmpty);
      expect(assistant.isNewChat, isTrue);
    });

    test('should be gone when their time ran out while Apollo was not '
        'running', () async {
      await autoDismiss.choose(limit);
      await leaveOpen(['trip']);
      stack.clock.advance(limit);

      shelf = await ChatShelf.load(shelved, now: stack.clock.now);
      await restartAssistant();
      await open(resume: true);

      expect(shelf.ids, isEmpty);
      expect(assistant.isNewChat, isTrue);
    });

    test('should leave at once when a shorter time is chosen, and stay when '
        'it is turned off', () async {
      await autoDismiss.choose(const Duration(days: 1));
      await leaveOpen(['trip']);
      await pass(const Duration(hours: 1));
      expect(shelf.ids, ['trip']);

      await autoDismiss.choose(limit);
      expect(shelf.ids, isEmpty);

      await leaveOpen(['lunch']);
      await autoDismiss.choose(null);
      await pass(const Duration(days: 1));
      expect(shelf.ids, ['lunch']);
    });

    test('should keep an unsent draft', () async {
      await autoDismiss.choose(limit);
      await open(resume: true);
      assistant.openConversation('trip');
      assistant.chat.page.fillDraft('Tram 28', attachments: const []);
      await close();
      await pass(limit);

      await open(resume: true);
      assistant.openConversation('trip');

      expect(assistant.chat.page.draft, 'Tram 28');
    });
  });

  group('A screenshot', () {
    test('should be taken whatever Hermes itself may see', () async {
      preferences.seesScreen = false;
      await open();

      expect(await assistant.takeScreenshot(), platform.screen.image);
    });

    for (final (failure, message) in [
      (
        ScreenCaptureFailure.denied,
        'Allow Apollo to see your screen to take a screenshot.',
      ),
      (ScreenCaptureFailure.blocked, 'This app doesn’t allow screenshots.'),
      (ScreenCaptureFailure.failed, 'Couldn’t take a screenshot. Try again.'),
    ]) {
      test('should say why it is missing when ${failure.name}', () async {
        await open();
        platform.captureFailure = failure;

        await expectLater(
          assistant.takeScreenshot(),
          throwsA(
            isA<AttachmentSelectionException>().having(
              (error) => error.message,
              'message',
              message,
            ),
          ),
        );
      });
    }
  });

  group('Unsent messages', () {
    void write(String text, {List<OutgoingAttachment> attachments = const []}) {
      assistant.chat.page.fillDraft(text, attachments: attachments);
    }

    test('should be back in the text field when they cannot be '
        'stored', () async {
      await open();
      await stack.db.customStatement(
        'CREATE TRIGGER full BEFORE INSERT ON outbox_messages '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      );
      await expectLater(
        assistant.submit('Which stop?', attachments: [_photo]),
        throwsA(anything),
      );
      expect(assistant.chat.page.draft, 'Which stop?');
      expect(assistant.chat.page.draftAttachments, [_photo]);
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should have left before the draft moves elsewhere', () async {
      await open();
      unawaited(assistant.submit('Which stop?'));
      await assistant.settle();
      expect(assistant.chat.activeConversationId, 'conv-1');
      expect(assistant.chat.page.draft, isEmpty);
    });

    test('should wait in their own chat', () async {
      await ask('Which stop?');
      write('And back', attachments: [_photo]);
      assistant.startNewChat();
      expect(assistant.chat.page.draft, isEmpty);
      expect(assistant.chat.page.draftAttachments, isEmpty);
      write('Buy milk');

      assistant.openConversation('conv-1');
      expect(assistant.chat.page.draft, 'And back');
      expect(assistant.chat.page.draftAttachments, [_photo]);
      assistant.openConversation('trip');
      expect(assistant.chat.page.draft, isEmpty);
      await open(resume: true, chat: 'conv-1');
      expect(assistant.chat.page.draft, 'And back');

      assistant.startNewChat();
      await close();
      await open();
      expect(assistant.isNewChat, isTrue);
      expect(assistant.chat.page.draft, 'Buy milk');
    });

    test('should not come back once sent or deleted', () async {
      await open();
      write('Buy milk');
      await open();
      write('');
      await open();
      expect(assistant.chat.page.draft, isEmpty);
    });

    test('should survive opening a search hit in the same chat', () async {
      await ask('Which stop?');
      write('And back');
      assistant.openConversation('conv-1', messageId: 1);
      expect(assistant.chat.page.draft, 'And back');
    });

    for (final returned in [false, true]) {
      test('should go back to the chat they were meant for when they fail '
          '${returned ? 'after returning to it' : 'elsewhere'}', () async {
        final answer = Completer<void>();
        stack.gatewayClient.onRespondToPrompt = (_) => answer.future;
        await ask('Plan a trip');
        await prompt(ChatQuestionPrompt(question: 'Which city?'));
        unawaited(assistant.submit('Lisboa'));
        await pumpEventQueue();
        assistant.startNewChat();
        if (returned) {
          assistant.openConversation('conv-1');
          write('Or Porto');
        }
        answer.completeError(const ChatGatewayUnavailableException('Timeout'));
        await pumpEventQueue();
        if (!returned) {
          expect(assistant.chat.page.draft, isEmpty);
          assistant.openConversation('conv-1');
        }
        expect(
          assistant.chat.page.draft,
          returned ? 'Or Porto\nLisboa' : 'Lisboa',
        );
      });
    }

    test('should be gone once unpaired', () async {
      await open();
      write('Buy milk');
      assistant.openConversation('trip');
      write('And back');
      assistant.unpair();
      expect(assistant.chat.page.draft, isEmpty);
      assistant.openConversation('trip');
      expect(assistant.chat.page.draft, isEmpty);
    });
  });

  group('Closing the sheet', () {
    test('should keep the connection until the reply lands', () async {
      await open();
      unawaited(assistant.submit('Which stop?'));
      await close();
      expect(assistant.needsConnection, isTrue);
      await startTurn();
      expect(platform.renders.last.mood, AssistantMood.working);
      expect(platform.renders.last.title, 'Which stop?');
      expect(assistant.needsConnection, isTrue);
      await finishTurn('Portas do Sol');
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should go on without the bubble until the reply lands', () async {
      await ask('Which stop?');
      await close();
      await android(const AssistantDismissed());
      expect(platform.renders.last.mood, AssistantMood.working);
      expect(assistant.needsConnection, isTrue);
      await finishTurn('Portas do Sol');
      expect(platform.renders.last.title, isNull);
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });
  });

  group('Losing the connection', () {
    Future<void> goOffline() async {
      stack.gatewayClient
        ..connectError = const ChatGatewayUnavailableException('Offline')
        ..emitConnectionState(ChatGatewayConnectionState.disconnected);
      await pumpEventQueue();
    }

    Future<void> comeBack() async {
      stack.gatewayClient.connectError = null;
      await stack.service.reconnectNow();
      await pumpEventQueue();
    }

    test('should keep the message in the chat until Hermes is back', () async {
      await goOffline();
      await open();
      await send('Still there?');
      final waiting = assistant.chat.activeTimeline.single;
      expect(
        (waiting as OutboxMessageEntry).outboxMessage.text,
        'Still there?',
      );
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isTrue);
      await comeBack();
      expect(assistant.mood, AssistantMood.working);
      await startTurn();
      await finishTurn('Yes');
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should keep reconnecting for a reply Hermes still owes', () async {
      await ask('Which stop?');
      await close();
      await goOffline();
      expect(assistant.needsConnection, isTrue);
      stack.gatewayClient.syncedConversations = [
        Conversation(
          id: 'conv-1',
          latestMessageId: 1,
          updatedAt: stack.clock.now(),
        ),
      ];
      await comeBack();
      await turn(ChatTurnStatus.started);
      expect(platform.renders.last.mood, AssistantMood.working);
      await finishTurn('Portas do Sol');
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should get back to a question in another chat', () async {
      platform.currentState = (
        selected: true,
        screenAccess: true,
        microphone: true,
      );
      await ask('What is this?');
      assistant.openConversation('trip');
      await close();
      await goOffline();
      expect(assistant.needsConnection, isTrue);
      expect(assistant.screenConversationId, isNull);

      stack.gatewayClient.syncedConversations = [
        Conversation(
          id: 'conv-1',
          latestMessageId: 1,
          updatedAt: stack.clock.now(),
        ),
      ];
      await comeBack();
      await turn(
        ChatTurnStatus.started,
        question: stack.gatewayClient.sentMessages.last.clientMessageId,
      );
      expect(assistant.screenConversationId, 'conv-1');

      await goOffline();
      await comeBack();
      await say('A tram');
      expect(assistant.needsConnection, isFalse);
      expect(assistant.screenConversationId, isNull);
      await goOffline();
      expect(assistant.needsConnection, isFalse);
    });

    test('should turn the message into a draft when the relay is out of '
        'reach', () async {
      await stack.service.disconnect();
      stack.gatewayClient.connectError = const ChatGatewayUnavailableException(
        'No relay',
        reason: ChatUnreachableReason.relay,
      );
      await connect();
      await open();
      await send('Remember this');
      expect(assistant.chat.page.draft, 'Remember this');
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should rest after a refused message until it is retried', () async {
      stack.gatewayClient.sendError = const ChatSendRejectedException('No');
      await open();
      await send('Try this');
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
      stack.gatewayClient.sendError = null;
      await assistant.chat.retryOutboxMessage('msg-1');
      await pumpEventQueue();
      expect(assistant.mood, AssistantMood.working);
      await startTurn();
      await finishTurn('Done');
      expect(assistant.mood, AssistantMood.resting);
    });
  });

  group('Looks at the screen', () {
    void androidAllowsScreen({required bool allowed}) => platform.currentState =
        (selected: true, screenAccess: allowed, microphone: true);

    SharedScreen seen() => (
      image: platform.screen.image,
      app: platform.screen.app,
      elements: null,
    );

    Future<void> look(String id, {String chat = 'conv-1'}) =>
        hermes(ChatScreenRequestEvent(requestId: id, conversationId: chat));

    Future<void> failToLook() => hermes(
      const ChatStepEvent(
        conversationId: 'conv-1',
        step: ActivityStep(
          stepId: 'look',
          kind: ActivityStepKind.tool,
          status: ActivityStepStatus.completed,
          toolName: 'look_at_screen',
          result: '{"error": "Its screen access is turned off."}',
        ),
      ),
    );

    for (final (:setting, :android, :offered) in [
      (setting: true, android: true, offered: true),
      (setting: true, android: false, offered: true),
      (setting: false, android: true, offered: false),
    ]) {
      test('should ${offered ? '' : 'not '}be offered to Hermes '
          'when the setting is ${setting ? 'on' : 'off'} and Android '
          '${android ? 'allows' : 'blocks'} it', () async {
        androidAllowsScreen(allowed: android);
        preferences.seesScreen = setting;
        await ask('What is this?');
        await finishTurn('A tram');
        await assistant.submit('Where does it go?');
        await pumpEventQueue();
        expect(
          [
            for (final message in stack.gatewayClient.sentMessages)
              (message.text, message.canShowScreen),
          ],
          [('What is this?', offered), ('Where does it go?', offered)],
        );
      });
    }

    test('should not be offered with a message from the app', () async {
      await ask('What is this?');
      await finishTurn('A tram');
      await assistant.chat.submitMessage('Thanks');
      await pumpEventQueue();
      expect(stack.gatewayClient.sentMessages.last.canShowScreen, isFalse);
    });

    test('should share a fresh picture for the open chat', () async {
      await ask('What is this?');
      await look('look-1');
      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: seen()),
      ]);
      expect(stack.gatewayClient.refusedScreens, isEmpty);
    });

    test('should each be answered when they come in quickly', () async {
      await ask('What is this?');
      stack.gatewayClient
        ..emitEvent(
          const ChatScreenRequestEvent(
            requestId: 'a',
            conversationId: 'conv-1',
          ),
        )
        ..emitEvent(
          const ChatScreenRequestEvent(
            requestId: 'b',
            conversationId: 'conv-1',
          ),
        );
      await pumpEventQueue();
      expect(
        [
          for (final shared in stack.gatewayClient.sharedScreens)
            shared.requestId,
        ],
        ['a', 'b'],
      );
      expect(platform.captures, 2);
    });

    for (final reason in ScreenCaptureFailure.values) {
      test('should report that Android answered ${reason.name}', () async {
        await ask('What is this?');
        platform.captureFailure = reason;
        await look('look-1');
        expect(stack.gatewayClient.refusedScreens, [
          (requestId: 'look-1', reason: reason),
        ]);
        expect(stack.gatewayClient.sharedScreens, isEmpty);
      });
    }

    for (final (where, isOpen) in [
      ('with another chat open', true),
      ('after closing the sheet on another chat', false),
    ]) {
      test('should go on $where until Hermes is done', () async {
        await ask('What is this?');
        assistant.openConversation('trip');
        if (!isOpen) await close();
        await pumpEventQueue();

        expect(assistant.screenConversationId, 'conv-1');
        expect(assistant.needsConnection, isTrue);
        await look('elsewhere', chat: 'trip');
        await look('look-1');
        await finishTurn('A tram');
        await look('late');

        expect(assistant.screenConversationId, isNull);
        expect(assistant.needsConnection, isFalse);
        expect(stack.gatewayClient.sharedScreens, [
          (requestId: 'look-1', screen: seen()),
        ]);
        expect(stack.gatewayClient.refusedScreens, [
          (requestId: 'elsewhere', reason: ScreenCaptureFailure.closed),
          (requestId: 'late', reason: ScreenCaptureFailure.closed),
        ]);
      });
    }

    for (final hasStarted in [true, false]) {
      test(
        'should never pause while switching away and back '
        '${hasStarted ? 'while Hermes works' : 'before it starts'}',
        () async {
          await open();
          await send('What is this?');
          if (hasStarted) await startTurn();
          final seen = <String?>{};
          assistant.addListener(() => seen.add(assistant.screenConversationId));

          assistant.openConversation('trip');
          await pumpEventQueue();
          assistant.openConversation('conv-1');
          await pumpEventQueue();
          if (!hasStarted) await startTurn();
          await look('look-1');

          expect(seen, {'conv-1'});
          expect(stack.gatewayClient.sharedScreens, hasLength(1));
          await finishTurn('A tram');
          expect(assistant.screenConversationId, isNull);
        },
      );
    }

    test('should be possible at once in a brand-new chat', () async {
      await open();
      expect(await assistant.submit('What is this?'), isTrue);
      await pumpEventQueue();
      final sent = stack.gatewayClient.sentMessages.last;
      stack.gatewayClient
        ..emitEvent(
          ChatIncomingMessageEvent(
            IncomingChatMessage(
              conversationId: sent.conversationId,
              serverMessageId: ++lastMessageId,
              clientMessageId: sent.clientMessageId,
              role: ChatMessageRole.user,
              content: sent.text,
              createdAt: stack.clock.now(),
            ),
          ),
        )
        ..emitEvent(
          ChatTurnEvent(
            conversationId: sent.conversationId,
            status: ChatTurnStatus.started,
            clientMessageId: sent.clientMessageId,
          ),
        )
        ..emitEvent(
          ChatScreenRequestEvent(
            requestId: 'look-1',
            conversationId: sent.conversationId,
          ),
        );
      await pumpEventQueue();

      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: seen()),
      ]);
    });

    test('should belong to the latest of two running questions', () async {
      await ask('What is this?');
      await ask('And this?');
      final second = assistant.chat.activeConversationId!;
      expect(second, isNot('conv-1'));
      expect(assistant.screenConversationId, second);

      await finishTurn('A tram');
      expect(assistant.screenConversationId, 'conv-1');
    });

    test('should go on in every chat without the bubble', () async {
      await ask('What is this?');
      await ask('And this?');
      final second = assistant.chat.activeConversationId;
      await close();
      await android(const AssistantDismissed());
      expect(assistant.screenConversationId, second);

      await finishTurn('A tram');
      expect(assistant.screenConversationId, 'conv-1');
    });

    test('should not come back for a question that was stopped', () async {
      await ask('What is this?');
      await pressStop();
      assistant.openConversation('trip');
      await pumpEventQueue();
      assistant.openConversation('conv-1');
      await pumpEventQueue();
      expect(assistant.screenConversationId, isNull);
    });

    test(
      'should already be possible while the question is on its way',
      () async {
        await open();
        await send('What is this?');
        await close();
        expect(assistant.screenConversationId, 'conv-1');
        await startTurn();
        expect(assistant.screenConversationId, 'conv-1');
      },
    );

    test('should survive opening the sheet again', () async {
      await ask('What is this?');
      await close();
      final picture = platform.pendingCapture = Completer();
      await look('look-1');
      await open(resume: true);
      picture.complete(platform.screen);
      await pumpEventQueue();
      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: seen()),
      ]);
    });

    Future<void> recordFromDesktop() => hermes(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: 'conv-1',
          serverMessageId: ++lastMessageId,
          clientMessageId: 'from-the-desktop',
          role: ChatMessageRole.user,
          content: 'And this?',
          createdAt: stack.clock.now(),
        ),
      ),
    );

    Future<void> askElsewhere() async {
      await recordFromDesktop();
      await turn(ChatTurnStatus.started, question: 'from-the-desktop');
    }

    test('should last while a queued question waits and then runs', () async {
      await ask('What is this?');
      expect(await assistant.submit('/queue Second'), isTrue);
      await close();
      expect(assistant.screenConversationId, 'conv-1');
      await finishTurn('A tram');
      expect(assistant.screenConversationId, isNull);
      await startTurn();
      expect(assistant.screenConversationId, 'conv-1');
      await finishTurn('Another tram');
      expect(assistant.screenConversationId, isNull);
    });

    test('should not pass from a queued question to one recorded before '
        'it', () async {
      await ask('What is this?');
      expect(await assistant.submit('/queue Second'), isTrue);
      await close();
      await recordFromDesktop();
      expect(assistant.screenConversationId, isNull);
      await look('look-1');
      await finishTurn('A tram');
      await turn(ChatTurnStatus.started);
      expect(assistant.screenConversationId, isNull);
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-1', reason: ScreenCaptureFailure.closed),
      ]);
      expect(platform.captures, 0);
      await finishTurn('For the desktop');
      await startTurn();
      expect(assistant.screenConversationId, 'conv-1');
    });

    test('should not come with a command sent while Hermes works for another '
        'device', () async {
      await ask('What is this?');
      await finishTurn('A tram');
      await askElsewhere();
      expect(await assistant.submit('/status'), isTrue);
      await close();
      expect(sentTexts().last, '/status');
      await startTurn();
      expect(platform.renders.last.mood, AssistantMood.working);
      expect(assistant.screenConversationId, isNull);
    });

    test('should not come with a message that failed to send', () async {
      await ask('What is this?');
      await finishTurn('A tram');
      stack.gatewayClient.sendError = const ChatSendRejectedException(
        'Too busy',
      );
      expect(await assistant.submit('And this?'), isTrue);
      await close();
      await askElsewhere();
      expect(assistant.screenConversationId, isNull);
    });

    test('should be refused for a question asked elsewhere, also in the open '
        'chat', () async {
      await ask('What is this?');
      await finishTurn('A tram');
      await close();
      await askElsewhere();
      expect(platform.renders.last.mood, AssistantMood.working);
      await open(resume: true, chat: 'conv-1');
      expect(assistant.screenConversationId, isNull);
      await look('look-1');
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-1', reason: ScreenCaptureFailure.closed),
      ]);
    });

    test('should be refused for a turn Hermes starts on its own', () async {
      await ask('What is this?');
      await finishTurn('A tram');
      await turn(ChatTurnStatus.started);
      expect(assistant.chat.isActiveConversationWorking, isTrue);
      expect(assistant.screenConversationId, isNull);
      await look('look-1');
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-1', reason: ScreenCaptureFailure.closed),
      ]);
    });

    test('should not pass from a failed question to one asked '
        'elsewhere', () async {
      await ask('What is this?');
      await close();
      await turn(ChatTurnStatus.failed);
      expect(assistant.screenConversationId, isNull);
      await askElsewhere();
      expect(assistant.screenConversationId, isNull);
    });

    test('should not come with answering a question that was asked '
        'elsewhere', () async {
      await ask('What is this?');
      await finishTurn('A tram');
      await askElsewhere();
      await prompt(ChatQuestionPrompt(question: 'Which one?'));
      expect(await assistant.submit('The yellow one'), isTrue);
      await hermes(const ChatPromptClosedEvent('prompt:1'));
      expect(assistant.screenConversationId, isNull);
      await close();
      expect(assistant.screenConversationId, isNull);
    });

    test('should last while the user answers a question from Hermes', () async {
      await ask('What is this?');
      await prompt(ChatQuestionPrompt(question: 'Which one?'));
      expect(await assistant.submit('The yellow one'), isTrue);
      await hermes(const ChatPromptClosedEvent('prompt:1'));
      await close();
      expect(assistant.screenConversationId, 'conv-1');
    });

    test('should be refused for another chat or a stopped turn', () async {
      await ask('What is this?');
      await look('elsewhere', chat: 'trip');
      await pressStop();
      await close();
      await look('stopped');
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'elsewhere', reason: ScreenCaptureFailure.closed),
        (requestId: 'stopped', reason: ScreenCaptureFailure.closed),
      ]);
      expect(platform.captures, 0);
    });

    test('should deliver a picture although the bubble is dismissed '
        'meanwhile', () async {
      await ask('What is this?');
      await close();
      final picture = platform.pendingCapture = Completer();
      await look('look-1');
      await android(const AssistantDismissed());
      picture.complete(platform.screen);
      await pumpEventQueue();
      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: seen()),
      ]);
    });

    test('should go on after the connection dropped during one', () async {
      await ask('What is this?');
      stack.gatewayClient.screenError = const ChatGatewayUnavailableException(
        'Connection lost',
      );
      await look('look-1');
      platform.captureFailure = ScreenCaptureFailure.blocked;
      await look('look-2');
      stack.gatewayClient.screenError = null;
      platform.captureFailure = null;
      await look('look-3');
      expect(stack.gatewayClient.sharedScreens.last.requestId, 'look-3');
    });

    test('should end once the setting is turned off', () async {
      await ask('What is this?');
      await close();
      expect(assistant.screenConversationId, 'conv-1');
      preferences.seesScreen = false;
      int? answersBeforeWithdrawing;
      assistant.addListener(() {
        if (assistant.screenConversationId != null) return;
        answersBeforeWithdrawing ??= stack.gatewayClient.refusedScreens.length;
      });
      await look('look-1');
      expect(answersBeforeWithdrawing, 1);
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-1', reason: ScreenCaptureFailure.denied),
      ]);
      expect(platform.captures, 0);
    });

    test('should offer access again once it was taken away', () async {
      platform.captureFailure = ScreenCaptureFailure.denied;
      await ask('What is this?');
      await look('look-1');

      await failToLook();

      expect(assistant.offersScreenAccess, isTrue);
    });

    test('should wait for access when Android cannot tell', () async {
      platform.failure = AssistantFailure.failed;
      await open();
      expect(assistant.screenConversationId, isNull);
    });

    test('should offer missing access once per opening', () async {
      androidAllowsScreen(allowed: false);
      await ask('What is this?');
      expect(assistant.offersScreenAccess, isFalse);
      await failToLook();
      expect(assistant.offersScreenAccess, isTrue);

      expect(await assistant.submit('/status'), isTrue);
      await failToLook();
      expect(assistant.offersScreenAccess, isFalse);

      await close();
      await open(resume: true);
      expect(assistant.offersScreenAccess, isTrue);
      androidAllowsScreen(allowed: true);
      await assistant.allowScreenAccess();
      expect(platform.screenAccessRequests, 1);
      expect(assistant.offersScreenAccess, isFalse);
      expect(assistant.screenConversationId, 'conv-1');
    });

    test('should offer missing access when a look that was already running '
        'fails', () async {
      androidAllowsScreen(allowed: false);
      await ask('What is this?');
      await hermes(
        const ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'look',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.running,
            toolName: 'look_at_screen',
          ),
        ),
      );
      expect(assistant.offersScreenAccess, isFalse);
      var changes = 0;
      assistant.addListener(() => changes++);

      await failToLook();

      expect(assistant.offersScreenAccess, isTrue);
      expect(changes, 1);
    });

    test('should not offer access that is allowed or switched off', () async {
      await ask('What is this?');
      await failToLook();
      expect(assistant.offersScreenAccess, isFalse);

      androidAllowsScreen(allowed: false);
      preferences.seesScreen = false;
      await close();
      await open(resume: true);
      expect(assistant.offersScreenAccess, isFalse);
    });
  });
}

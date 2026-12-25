import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/assistant/domain/assistant_place.dart';
import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/assistant_preferences.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/chat/domain/attachment_files.dart';
import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/chat/domain/voice_recorder.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/appearance_fakes.dart';
import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/phone_control_fakes.dart';
import '../../support/speech_fakes.dart';

const OrbPlace _seat = (centerX: 540.0, centerY: 1900.0, diameter: 136.5);

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeSpeechInput input;
  late FakeSpeechOutput output;
  late FakeVoiceRecorder recorder;
  late MemoryAssistantPreferencesRepository preferences;
  late AssistantController assistant;
  late AppearanceController appearance;
  late ChatShelf shelf;
  late int lastMessageId;
  late bool paired;

  Future<void> connect() => stack.service.connect(
    ChatGatewayTarget(
      relayUri: Uri.parse('wss://relay.test'),
      mailboxId: 'mailbox',
      deviceId: 'phone',
      deviceSecret: Uint8List(32),
      pluginPublicKey: Uint8List(32),
    ),
  );

  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    input = FakeSpeechInput();
    output = FakeSpeechOutput();
    recorder = FakeVoiceRecorder();
    preferences = MemoryAssistantPreferencesRepository(handsFree);
    lastMessageId = 0;
    paired = true;
    shelf = await ChatShelf.load(MemoryChatShelfRepository());
    appearance = AppearanceController(repository: MemoryAppearanceRepository());
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      input: input,
      output: output,
      recorder: recorder,
      preferences: preferences,
      isPaired: () => paired,
      shelf: shelf,
      appearance: appearance,
      phoneControl: FakePhoneControl(),
      phoneControlPreferences: MemoryPhoneControlPreferencesRepository(),
    )..layout(coversNavigationBar: true, seat: _seat);
    await assistant.initialize();
    await connect();
    await pumpEventQueue();
  });
  tearDown(() async {
    assistant.dispose();
    await pumpEventQueue();
    await stack.dispose();
  });

  Future<void> android(AssistantEvent event) async {
    platform.emit(event);
    await pumpEventQueue();
  }

  Future<void> open({bool resume = false, String? chat}) =>
      android(AssistantOpened(resume: resume, conversationId: chat));
  Future<void> close() => android(const AssistantClosed());

  Future<void> pressMic() async {
    if (assistant.mood == AssistantMood.listening) {
      unawaited(assistant.finishTalking());
    } else {
      unawaited(assistant.talk());
    }
    await pumpEventQueue();
  }

  Future<void> replyFades() =>
      Future<void>.delayed(const Duration(milliseconds: 310));

  Future<void> pressStop() async {
    unawaited(assistant.stopWork());
    await pumpEventQueue();
  }

  Future<void> hear(ListenEvent event) async {
    input.emit(event);
    await pumpEventQueue();
  }

  Future<void> openAndTalk() async {
    await open();
    await pressMic();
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
      timestamp: stack.clock.now(),
    ),
  );

  Future<void> startTurn() async {
    final sent = stack.gatewayClient.sentMessages.last;
    await hermes(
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
    await turn(ChatTurnStatus.started, question: sent.clientMessageId);
  }

  Future<void> say(
    String text, {
    List<ChatAttachment> attachments = const [],
  }) => hermes(
    ChatIncomingMessageEvent(
      IncomingChatMessage(
        conversationId: stack.gatewayClient.sentMessages.last.conversationId,
        serverMessageId: ++lastMessageId,
        role: ChatMessageRole.assistant,
        content: text,
        attachments: attachments,
        createdAt: stack.clock.now(),
      ),
    ),
  );

  Future<void> finishTurn(String reply) async {
    await say(reply);
    await turn(ChatTurnStatus.finished);
  }

  Future<void> ask(String text) async {
    await openAndTalk();
    await hear(Heard(text));
    await startTurn();
  }

  List<String> sentTexts() => [
    for (final message in stack.gatewayClient.sentMessages) message.text,
  ];

  Future<void> prompt(
    ChatPromptKind kind, {
    ChatQuestionPrompt? question,
    ChatApprovalPrompt? approval,
    ChatChoicePickerPrompt? choicePicker,
  }) => hermes(
    ChatPromptEvent(
      ChatActivePrompt(
        kind: kind,
        promptId: 'prompt:1',
        conversationId: stack.gatewayClient.sentMessages.last.conversationId,
        timestamp: stack.clock.now(),
        question: question,
        approval: approval,
        choicePicker: choicePicker,
      ),
    ),
  );

  Future<void> askPermission() => prompt(
    ChatPromptKind.approval,
    approval: ChatApprovalPrompt(command: 'rm x', actions: const []),
  );

  group('Opening the assistant', () {
    test('should start a new chat with the microphone off', () async {
      await ask('First question');
      await open();
      expect(assistant.isOpen, isTrue);
      expect(assistant.chat.activeConversationId, isNull);
      expect(assistant.isNewChat, isTrue);
      expect(input.isListening, isFalse);
      expect(platform.renders.last, (
        mood: AssistantMood.resting,
        appearance: AppearanceMode.auto,
        coversNavigationBar: true,
        title: 'First question',
        seat: _seat,
        live: null,
        approval: null,
        sharing: null,
      ));
    });

    test('should return to a reply without listening', () async {
      await ask('Which stop?');
      await close();
      await finishTurn('Portas do Sol');
      await open(resume: true, chat: 'conv-1');
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.chat.activeConversationId, 'conv-1');
      expect(input.isListening, isFalse);
      expect(output.texts, isEmpty);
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

    test('should keep an unfinished send out of a chat opened right after '
        'it', () async {
      await openAndTalk();
      input.emit(const Heard('Old question'));
      await Future<void>.delayed(Duration.zero);
      platform
        ..emit(const AssistantClosed())
        ..emit(const AssistantOpened(resume: false));
      await pumpEventQueue();
      expect(sentTexts(), ['Old question']);
      expect(assistant.chat.activeConversationId, isNull);
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.chat.page.draft, isEmpty);
    });

    test(
      'should interrupt the old chat after moving on to a new one',
      () async {
        await ask('First');
        await pressMic();
        final stop = stack.gatewayClient.pendingStopCompleter = Completer();
        input.emit(const Heard('Follow-up'));
        await pumpEventQueue();
        await open();
        stop.complete(ChatStopReceipt(conversationId: 'conv-1', stopped: true));
        await pumpEventQueue();
        final sent = stack.gatewayClient.sentMessages.last;
        expect((sent.conversationId, sent.text), ('conv-1', 'Follow-up'));
        expect(assistant.chat.activeConversationId, isNull);
      },
    );

    test('should not redraw the sheet for every part of a thought', () async {
      await ask('Which stop?');
      await hermes(
        ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'thought',
            kind: ActivityStepKind.thought,
            status: ActivityStepStatus.running,
            timestamp: stack.clock.now(),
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
        ..layout(coversNavigationBar: true, seat: _seat)
        ..layout(coversNavigationBar: false, seat: _seat)
        ..layout(coversNavigationBar: false, seat: null);
      expect(
        [
          for (final render in platform.renders)
            (render.coversNavigationBar, render.seat),
        ],
        [(false, _seat), (false, null)],
      );
    });

    test('should recolor the bubble as soon as the colors change', () async {
      await appearance.setMode(AppearanceMode.dark);

      expect(platform.renders.last.appearance, AppearanceMode.dark);
    });

    test('should show an earlier chat without reading it aloud', () async {
      await ask('First');
      await open();
      assistant.openConversation('conv-1');
      await pumpEventQueue();
      expect(assistant.mood, AssistantMood.working);
      expect(platform.renders.last.title, 'First');
      expect(input.isListening, isFalse);
      await finishTurn('Late answer');
      expect(assistant.mood, AssistantMood.resting);
      expect(output.texts, isEmpty);
    });

    test('should survive two gestures in a row', () async {
      platform
        ..emit(const AssistantOpened(resume: false))
        ..emit(const AssistantOpened(resume: false));
      await pumpEventQueue();
      expect(assistant.openings, 1);
      await pressMic();
      await hear(const Heard('Hello'));
      expect(sentTexts(), ['Hello']);
    });
  });

  group('The chat behind the bubble', () {
    test('should be the one Android names, without listening', () async {
      await ask('First');
      await finishTurn('Yes');
      final first = assistant.chat.activeConversationId!;
      await ask('Second');
      await close();

      await open(resume: true, chat: first);

      expect(assistant.chat.activeConversationId, first);
      expect(input.isListening, isFalse);
    });

    test('should stay the last one after an unused new chat', () async {
      await ask('Which stop?');
      final id = assistant.chat.activeConversationId;
      await open();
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

    test('should not be one that was dismissed', () async {
      await ask('Which stop?');
      await open();
      await close();
      await android(const AssistantDismissed());

      expect(platform.renders.last.title, isNull);
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should be the newest of all until one was used here', () async {
      expect(assistant.lastConversationId, isNull);
      for (final (index, id) in ['older', 'newest', 'old'].indexed) {
        await stack.conversations.upsert(
          Conversation(
            id: id,
            createdAt: stack.clock.now(),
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
      await open();
      assistant.chat.page.draft = 'And the way back?';
      await close();
      await finishTurn('Portas do Sol');
      expect(assistant.lastConversationId, isNull);

      await open(resume: true);
      expect(assistant.chat.page.draft, 'And the way back?');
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
      platform.failure = AssistantFailure.unavailable;
      expect(await assistant.openLink(link), isFalse);
    });
  });

  group('Talking', () {
    test('should add the words to the draft and leave them there', () async {
      preferences.stored = defaultAssistantPreferences;
      await open();
      assistant.chat.page.draft = 'Olá,';
      await pressMic();
      expect(assistant.mood, AssistantMood.listening);
      await hear(const HeardPartial('東京の天気は'));
      expect(assistant.chat.page.draft, 'Olá, 東京の天気は');
      await hear(const Heard('東京の天気は ☔️'));
      expect(assistant.chat.page.draft, 'Olá, 東京の天気は ☔️');
      expect(assistant.mood, AssistantMood.resting);
      expect(sentTexts(), isEmpty);
    });

    test('should send what was heard after a quiet moment if the user wants '
        'that', () async {
      await openAndTalk();
      await hear(const HeardPartial('Which'));
      expect(sentTexts(), isEmpty);
      await hear(const Heard('Which stop?'));
      expect(sentTexts(), ['Which stop?']);
      expect(assistant.chat.page.draft, isEmpty);
      expect(assistant.mood, AssistantMood.working);
    });

    test('should let the words wait when the microphone is switched '
        'off', () async {
      await openAndTalk();
      await hear(const HeardPartial('Which'));
      await pressMic();
      expect(input.finishes, 1);
      expect(assistant.isFinishing, isTrue);
      await hear(const Heard('Which stop?'));
      expect(assistant.isFinishing, isFalse);
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.chat.page.draft, 'Which stop?');
      expect(sentTexts(), isEmpty);
    });

    group('when sent halfway', () {
      setUp(() async {
        preferences.stored = defaultAssistantPreferences;
        await open();
        assistant.chat.page.draft = 'Tell me:';
        await pressMic();
        await hear(const HeardPartial('Which'));
        unawaited(assistant.sendWords());
        await pumpEventQueue();
      });

      test('should wait for the last words', () async {
        expect(input.finishes, 1);
        expect(sentTexts(), isEmpty);
        await hear(const Heard('Which stop?'));
        expect(sentTexts(), ['Tell me: Which stop?']);
        expect(assistant.chat.page.draft, isEmpty);
        expect(assistant.mood, AssistantMood.working);
      });

      for (final reason in ListenFailure.values) {
        test('should send what is there after ${reason.name}', () async {
          await hear(ListenFailed(reason));
          expect(sentTexts(), ['Tell me: Which']);
          expect(assistant.problem, isNull);
        });
      }
    });

    final movesOn = <String, void Function()>{
      'the sheet closes': () => platform.emit(const AssistantClosed()),
      'a new chat starts': () => assistant.startNewChat(),
      'another chat opens': () => assistant.openConversation('trip'),
      'all chats open': () => assistant.showPlace(AssistantPlace.allChats),
      'the power button is held again': () =>
          platform.emit(const AssistantOpened(resume: false)),
    };
    for (final MapEntry(key: name, value: moveOn) in movesOn.entries) {
      test('should send the words that wait for their end when '
          '$name', () async {
        await openAndTalk();
        await hear(const HeardPartial('Which stop'));
        unawaited(assistant.sendWords());
        moveOn();
        await pumpEventQueue();
        expect(sentTexts(), ['Which stop']);
        expect(
          stack.gatewayClient.sentMessages.single.conversationId,
          'conv-1',
        );
        expect(assistant.chat.page.draft, isEmpty);
        expect(input.isListening, isFalse);
        await open();
        expect(assistant.chat.page.draft, isEmpty);
      });
    }

    test('should have words on their way in their chat before the draft '
        'moves elsewhere', () async {
      await openAndTalk();
      await hear(const HeardPartial('Which stop'));
      unawaited(assistant.sendWords());
      await assistant.settle();
      expect(assistant.chat.activeConversationId, 'conv-1');
      expect(assistant.chat.page.draft, isEmpty);
      await pumpEventQueue();
      expect(sentTexts(), ['Which stop']);
    });

    test('should bring the words back when they cannot be stored, and send '
        'them on another try', () async {
      await openAndTalk();
      assistant.chat.page.draftAttachments = [recorder.clip];
      await stack.db.customStatement(
        'CREATE TRIGGER full BEFORE INSERT ON outbox_messages '
        "BEGIN SELECT RAISE(ABORT, 'full'); END",
      );
      await hear(const Heard('Which stop?'));
      expect(assistant.chat.page.draft, 'Which stop?');
      expect(assistant.chat.page.draftAttachments, [recorder.clip]);
      expect(assistant.problem, AssistantProblem.unsent);
      expect(assistant.mood, AssistantMood.resting);

      await stack.db.customStatement('DROP TRIGGER full');
      await assistant.resolveProblem();
      await pumpEventQueue();
      expect(sentTexts(), ['Which stop?']);
      expect(assistant.chat.page.draft, isEmpty);
      expect(assistant.problem, isNull);
    });

    test('should stop when the user types and keep the text', () async {
      await openAndTalk();
      await hear(const HeardPartial('Which stop'));
      assistant.chat.page.draft = 'Which stops';
      assistant.edited('Which stops');
      expect(input.isListening, isFalse);
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.chat.page.draft, 'Which stops');
    });

    test('should bring back the draft after silence', () async {
      await open();
      assistant.chat.page.draft = 'Half a thought';
      await pressMic();
      await hear(const HeardPartial('Stop'));
      await hear(const ListenFailed(ListenFailure.silence));
      expect(assistant.chat.page.draft, 'Half a thought');
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.problem, isNull);
    });

    test('should rest when Android drops the request', () async {
      await openAndTalk();
      input.listen().listen(null);
      await pumpEventQueue();
      expect(assistant.mood, AssistantMood.resting);
    });

    for (final (failure, problem) in [
      (ListenFailure.permission, AssistantProblem.microphone),
      (ListenFailure.language, AssistantProblem.language),
      (ListenFailure.unavailable, AssistantProblem.speech),
      (ListenFailure.failed, AssistantProblem.speech),
    ]) {
      test('should offer a way out when listening fails with '
          '${failure.name}', () async {
        await openAndTalk();
        await hear(ListenFailed(failure));
        expect(assistant.mood, AssistantMood.resting);
        expect(assistant.problem, problem);
        await assistant.resolveProblem();
        await pumpEventQueue();
        expect(platform.microphoneRequests, failure == .permission ? 1 : 0);
        expect(input.downloads, failure == .language ? 1 : 0);
        expect(assistant.problem, isNull);
        expect(input.isListening, isTrue);
      });
    }

    test('should keep the problem when the microphone stays blocked', () async {
      platform.currentState = (
        selected: true,
        screenAccess: true,
        microphone: false,
        open: true,
      );
      await openAndTalk();
      await hear(const ListenFailed(ListenFailure.permission));
      await assistant.resolveProblem();
      expect(assistant.problem, AssistantProblem.microphone);
      expect(input.isListening, isFalse);
    });
  });

  group('Voice messages', () {
    void speechIs(SpeechRecognition recognition) => input.currentStatus = (
      recognition: recognition,
      language: 'English (United States)',
    );

    for (final recognition in [
      SpeechRecognition.download,
      SpeechRecognition.unsupported,
    ]) {
      test('should replace speech recognition when it is '
          '${recognition.name}', () async {
        speechIs(recognition);
        await openAndTalk();
        expect(assistant.isRecording, isTrue);
        expect(assistant.mood, AssistantMood.listening);
        await pressMic();
        expect(assistant.isRecording, isFalse);
        final sent = stack.gatewayClient.sentMessages.single;
        expect(sent.text, isEmpty);
        expect(sent.attachments, [recorder.clip]);
        expect(recorder.discarded, 0);
        await startTurn();
        await finishTurn('Heard you');
        expect(output.texts, ['Heard you']);
      });
    }

    test('should be sent from its own chat when a new one opens while it is '
        'being saved', () async {
      speechIs(SpeechRecognition.unsupported);
      final saving = Completer<void>();
      recorder.saving = saving.future;
      await openAndTalk();
      await pressMic();
      await close();
      expect(assistant.needsConnection, isTrue);
      await open();
      saving.complete();
      await pumpEventQueue();
      expect(stack.gatewayClient.sentMessages.single.attachments, [
        recorder.clip,
      ]);
      expect(assistant.chat.activeConversationId, isNull);
      expect(assistant.problem, isNull);
    });

    test('should report a recording that could not be saved', () async {
      speechIs(SpeechRecognition.unsupported);
      final saving = Completer<void>();
      recorder.saving = saving.future;
      await openAndTalk();
      await pressMic();
      expect(assistant.mood, AssistantMood.working);
      saving.completeError(const FormatException());
      await pumpEventQueue();
      expect(sentTexts(), isEmpty);
      expect(assistant.problem, AssistantProblem.speech);
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should be discarded when the sheet closes', () async {
      speechIs(SpeechRecognition.unsupported);
      await openAndTalk();
      await close();
      expect(recorder.discarded, 1);
      expect(sentTexts(), isEmpty);
    });

    testWidgets('should be discarded at the length limit', (tester) async {
      speechIs(SpeechRecognition.unsupported);
      final assistant = AssistantController(
        createChat: stack.controller.createView,
        platform: platform,
        input: input,
        output: output,
        recorder: recorder,
        preferences: preferences,
        isPaired: () => paired,
        shelf: shelf,
        appearance: AppearanceController(
          repository: MemoryAppearanceRepository(),
        ),
        phoneControl: FakePhoneControl(),
        phoneControlPreferences: MemoryPhoneControlPreferencesRepository(),
      );
      unawaited(assistant.talk());
      await tester.pump();
      expect(assistant.isRecording, isTrue);
      await tester.pump(maxVoiceMessageDuration);
      expect(assistant.isRecording, isFalse);
      expect(assistant.problem, AssistantProblem.recordingTooLong);
      expect(recorder.discarded, 1);
      assistant.dispose();
      await tester.pump();
    });

    for (final (access, problem) in [
      (MicrophoneAccess.denied, AssistantProblem.microphone),
      (MicrophoneAccess.usedByLive, AssistantProblem.speech),
    ]) {
      test('should report $problem when the microphone is $access', () async {
        speechIs(SpeechRecognition.unsupported);
        recorder.access = access;
        await openAndTalk();
        expect(assistant.problem, problem);
        expect(assistant.mood, AssistantMood.resting);
      });
    }
  });

  group('While Hermes works', () {
    test('should stop the turn and listen when asked for both', () async {
      await ask('Long task');
      unawaited(assistant.stopWork());
      unawaited(assistant.talk());
      await pumpEventQueue();
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
      expect(assistant.mood, AssistantMood.listening);
      await finishTurn('Partial answer');
      expect(output.texts, isEmpty);
    });

    test('should stop a turn that starts late', () async {
      final receipt = Completer<ChatSendReceipt>();
      stack.gatewayClient.onSendMessage = (_) => receipt.future;
      await openAndTalk();
      await hear(const Heard('Wrong question'));
      expect(assistant.mood, AssistantMood.working);
      await pressStop();
      expect(assistant.mood, AssistantMood.resting);
      expect(stack.gatewayClient.stopRequests, isEmpty);
      receipt.complete(
        ChatSendReceipt(
          conversationId: 'conv-1',
          clientMessageId: 'msg-1',
          deduplicated: false,
        ),
      );
      await startTurn();
      expect(stack.gatewayClient.stopRequests, ['conv-1']);
    });

    for (final alreadyOver in [false, true]) {
      test(
        'should stop a follow-up stopped while '
        '${alreadyOver ? 'nothing is left to stop' : 'the old turn ends'}',
        () async {
          await ask('First');
          final stop = stack.gatewayClient.pendingStopCompleter = Completer();
          unawaited(assistant.submit('Second'));
          await pumpEventQueue();
          await pressStop();
          expect(assistant.mood, AssistantMood.resting);
          stack.gatewayClient.pendingStopCompleter = null;
          stop.complete(
            ChatStopReceipt(conversationId: 'conv-1', stopped: !alreadyOver),
          );
          await pumpEventQueue();
          await turn(ChatTurnStatus.stopped);
          expect(stack.gatewayClient.stopRequests, ['conv-1']);
          await startTurn();
          expect(sentTexts(), ['First', 'Second']);
          expect(stack.gatewayClient.stopRequests, ['conv-1', 'conv-1']);
          expect(assistant.mood, AssistantMood.resting);
          await turn(ChatTurnStatus.stopped);
          await turn(ChatTurnStatus.started);
          expect(assistant.mood, AssistantMood.working);
        },
      );
    }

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

    for (final byVoice in [true, false]) {
      test('should stop the turn before a new '
          '${byVoice ? 'spoken' : 'typed'} message', () async {
        await ask('First');
        final stopsBeforeSend = <int>[];
        stack.gatewayClient.onSendMessage = (request) async {
          stopsBeforeSend.add(stack.gatewayClient.stopRequests.length);
          return ChatSendReceipt(
            conversationId: request.conversationId,
            clientMessageId: request.clientMessageId,
            deduplicated: false,
          );
        };
        if (byVoice) {
          unawaited(assistant.talk());
          await pumpEventQueue();
          await hear(const Heard('Second'));
        } else {
          await assistant.submit('Second');
        }
        await pumpEventQueue();
        expect(stopsBeforeSend, [1]);
        expect(sentTexts(), ['First', 'Second']);
        await turn(ChatTurnStatus.stopped);
        expect(assistant.mood, AssistantMood.working);
        await startTurn();
        await finishTurn('Second answer');
        expect(output.texts, byVoice ? ['Second answer'] : isEmpty);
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
      expect(output.texts, isEmpty);
    });
  });

  group('Words said while Hermes waits', () {
    Future<void> askWhichCity() => prompt(
      ChatPromptKind.question,
      question: ChatQuestionPrompt(question: 'Which city?'),
    );

    for (final byVoice in [true, false]) {
      test('should answer an open question when '
          '${byVoice ? 'spoken' : 'typed'}', () async {
        await ask('Plan a trip');
        await askWhichCity();
        if (byVoice) {
          await pressMic();
          expect(assistant.mood, AssistantMood.listening);
          await hear(const Heard('Lisboa'));
        } else {
          expect(await assistant.submit('Lisboa'), isTrue);
          await pumpEventQueue();
        }
        expect(stack.gatewayClient.promptResponses, [
          RecordedPromptResponse(
            promptId: 'prompt:1',
            conversationId: 'conv-1',
            text: 'Lisboa',
          ),
        ]);
        expect(stack.gatewayClient.stopRequests, isEmpty);
        expect(sentTexts(), ['Plan a trip']);
        expect(assistant.mood, AssistantMood.working);
        await finishTurn('Here is your trip');
        expect(output.texts, ['Here is your trip']);
      });
    }

    test('should become a draft when the answer does not arrive', () async {
      await ask('Plan a trip');
      await askWhichCity();
      stack.gatewayClient.respondError = const ChatGatewayUnavailableException(
        'Timed out',
      );
      await pressMic();
      await hear(const Heard('Lisboa'));
      expect(assistant.chat.page.draft, 'Lisboa');
      expect(assistant.chat.activePrompt, isNotNull);
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });

    test('should fall back to the spoken question when several answers '
        'fail', () async {
      final answers = [
        Completer<ChatRespondReceipt>(),
        Completer<ChatRespondReceipt>(),
      ];
      stack.gatewayClient.onRespondToPrompt = (_) =>
          answers[stack.gatewayClient.promptResponses.length - 1].future;
      await ask('Plan a trip');
      await askWhichCity();
      await pressMic();
      await hear(const Heard('Lisboa'));
      await pressMic();
      await hear(const Heard('Porto'));
      for (final answer in answers) {
        answer.completeError(const ChatGatewayUnavailableException('Timeout'));
        await pumpEventQueue();
      }
      expect(assistant.chat.page.draft, 'Lisboa\nPorto');
      await finishTurn('Here is your trip');
      expect(output.texts, ['Here is your trip']);
      output.emit(const Spoken());
      await close();
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
    });

    test('should keep listening when an earlier answer fails', () async {
      final answer = Completer<ChatRespondReceipt>();
      stack.gatewayClient.onRespondToPrompt = (_) => answer.future;
      await ask('Plan a trip');
      await askWhichCity();
      await pressMic();
      await hear(const Heard('Lisboa'));
      await pressMic();
      answer.completeError(const ChatGatewayUnavailableException('Timeout'));
      await pumpEventQueue();
      expect(assistant.chat.page.draft, 'Lisboa');
      expect(assistant.mood, AssistantMood.listening);
      await hear(const HeardPartial('and Porto'));
      expect(assistant.chat.page.draft, 'Lisboa and Porto');
    });

    test('should be added to when an earlier answer fails halfway', () async {
      final answer = Completer<ChatRespondReceipt>();
      stack.gatewayClient.onRespondToPrompt = (_) => answer.future;
      await ask('Plan a trip');
      await askWhichCity();
      await pressMic();
      await hear(const Heard('Lisboa'));
      await pressMic();
      await hear(const HeardPartial('and'));
      answer.completeError(const ChatGatewayUnavailableException('Timeout'));
      await pumpEventQueue();
      expect(assistant.chat.page.draft, 'Lisboa and');
      await hear(const HeardPartial('and Porto'));
      expect(assistant.chat.page.draft, 'Lisboa and Porto');
    });

    final withoutText = <String, Future<void> Function()>{
      'an approval': askPermission,
      'a choice-only question': () => prompt(
        ChatPromptKind.question,
        question: ChatQuestionPrompt(
          question: 'Which city?',
          choices: const [ChatPromptChoice(label: 'Lisboa')],
          allowFreeText: false,
        ),
      ),
      'a question with several answers': () => prompt(
        ChatPromptKind.question,
        question: ChatQuestionPrompt(
          question: 'Which cities?',
          choices: const [ChatPromptChoice(label: 'Lisboa')],
          multiSelect: true,
        ),
      ),
      'a picker': () => prompt(ChatPromptKind.choicePicker),
    };
    for (final MapEntry(key: name, value: show) in withoutText.entries) {
      for (final byVoice in [true, false]) {
        test('should become a draft for $name when '
            '${byVoice ? 'spoken' : 'typed'}', () async {
          await ask('Plan a trip');
          await show();
          if (byVoice) {
            await pressMic();
            await hear(const Heard('Porto'));
          } else {
            expect(await assistant.submit('Porto'), isFalse);
          }
          expect(assistant.chat.page.draft, 'Porto');
          expect(assistant.mood, AssistantMood.resting);
          expect(assistant.chat.activePrompt, isNotNull);
          expect(sentTexts(), ['Plan a trip']);
          expect(stack.gatewayClient.promptResponses, isEmpty);
          expect(stack.gatewayClient.stopRequests, isEmpty);
        });
      }
    }

    test('should not silence the reply to the spoken question', () async {
      await ask('Clean up');
      await askPermission();
      await pressMic();
      await hear(const Heard('Yes'));
      await hermes(
        ChatPromptClosedEvent(
          promptId: 'prompt:1',
          conversationId: 'conv-1',
          kind: ChatPromptKind.approval,
          reason: ChatPromptCloseReason.answered,
          timestamp: stack.clock.now(),
        ),
      );
      await finishTurn('Done');
      expect(output.texts, ['Done']);
    });

    test('should keep a voice message as a draft', () async {
      input.currentStatus = (
        recognition: SpeechRecognition.unsupported,
        language: '',
      );
      await open();
      await assistant.submit('Plan a trip');
      await pumpEventQueue();
      await startTurn();
      await askWhichCity();
      await pressMic();
      await pressMic();
      expect(assistant.chat.page.draftAttachments, [recorder.clip]);
      expect(stack.gatewayClient.promptResponses, isEmpty);
      expect(stack.gatewayClient.stopRequests, isEmpty);
    });
  });

  group('Replies', () {
    test('should be read as plain text and leave the microphone off', () async {
      await ask('Which stop?');
      expect(assistant.mood, AssistantMood.working);
      await finishTurn('Get off at **Portas do Sol**.');
      expect(assistant.mood, AssistantMood.speaking);
      output.emit(const Speaking(11, 24));
      await pumpEventQueue();
      final spoken = assistant.spokenReply!;
      final message =
          (assistant.chat.activeTimeline.last as PersistedMessageEntry).message;
      expect(spoken.messageId, message.identity);
      expect(spoken.text.substring(spoken.start, spoken.end), 'Portas do Sol');
      output.emit(const Spoken());
      await pumpEventQueue();
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.spokenReply, isNull);
      expect(input.isListening, isFalse);
    });

    test('should be read in full when very long', () async {
      final reply = List.filled(20000, 'olá 👋').join(' ');
      await ask('Tell me everything');
      await finishTurn(reply);
      expect(output.texts, [reply]);
    });

    test('should use the chosen voice', () async {
      preferences.stored = (
        screenAccess: true,
        readAloud: true,
        voice: 'en-gb-x-rjs-local',
        sendWhenQuiet: true,
      );
      await ask('Which stop?');
      await finishTurn('Portas do Sol');
      expect(output.spokenVoices, ['en-gb-x-rjs-local']);
    });

    test('should stay silent until reading aloud is turned on', () async {
      preferences.stored = (
        screenAccess: true,
        sendWhenQuiet: true,
        readAloud: false,
        voice: null,
      );
      await ask('Which stop?');
      await finishTurn('Portas do Sol');
      expect(output.texts, isEmpty);
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should stay silent after a typed question', () async {
      await open();
      await assistant.submit('Which stop?');
      await pumpEventQueue();
      await startTurn();
      await finishTurn('Portas do Sol');
      expect(output.texts, isEmpty);
    });

    test('should be read when the question was dictated and then '
        'sent', () async {
      preferences.stored = (
        screenAccess: true,
        sendWhenQuiet: false,
        readAloud: true,
        voice: null,
      );
      await openAndTalk();
      await hear(const Heard('Which stop?'));
      assistant.edited('Which stop is it?');
      await assistant.submit('Which stop is it?');
      await pumpEventQueue();
      await startTurn();
      await finishTurn('Portas do Sol');
      expect(output.texts, ['Portas do Sol']);
    });

    test('should stay silent once the dictated words were deleted', () async {
      preferences.stored = (
        screenAccess: true,
        sendWhenQuiet: false,
        readAloud: true,
        voice: null,
      );
      await openAndTalk();
      await hear(const Heard('Which stop?'));
      assistant.edited('');
      await assistant.submit('Which tram?');
      await pumpEventQueue();
      await startTurn();
      await finishTurn('The 28');
      expect(output.texts, isEmpty);
    });

    test('should stay silent when they only bring attachments', () async {
      await ask('Draw it');
      await say(
        '',
        attachments: [
          ChatAttachment(
            id: 'a' * 32,
            name: 'map.png',
            mimeType: 'image/png',
            sizeBytes: 3,
          ),
        ],
      );
      await turn(ChatTurnStatus.finished);
      expect(output.texts, isEmpty);
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should not talk over the user', () async {
      await ask('Clean up');
      await askPermission();
      await pressMic();
      await finishTurn('Done');
      expect(output.texts, isEmpty);
      expect(assistant.mood, AssistantMood.listening);
    });

    test('should be read only for the latest question', () async {
      await ask('First');
      await finishTurn('First answer');
      output.emit(const Spoken());
      await say('Unprompted news');
      await pressMic();
      await hear(const Heard('Second'));
      expect(output.texts, ['First answer']);
      await startTurn();
      await finishTurn('Second answer');
      expect(output.texts, ['First answer', 'Second answer']);
    });

    test('should stop when tapped or when Hermes asks something', () async {
      await ask('First');
      await finishTurn('First answer');
      await pressMic();
      expect(output.isSpeaking, isFalse);
      expect(assistant.mood, AssistantMood.listening);
      await replyFades();
      await hear(const Heard('Second'));
      await startTurn();
      await finishTurn('Second answer');
      expect(output.isSpeaking, isTrue);
      await askPermission();
      expect(output.isSpeaking, isFalse);
      expect(assistant.mood, AssistantMood.resting);
    });
  });

  group('The microphone', () {
    test('should stay off for as long as a reply is read aloud', () async {
      await ask('Which stop?');
      await finishTurn('Portas do Sol');

      expect(output.isSpeaking, isTrue);
      expect(input.isListening, isFalse);
      expect(assistant.soundLevel.value, isNull);
    });

    test('should not turn on before the end of an interrupted reply has '
        'faded', () async {
      await ask('Which stop?');
      await finishTurn('Portas do Sol');

      await pressMic();
      expect(output.isSpeaking, isFalse);
      expect(input.isListening, isFalse);

      await replyFades();
      expect(input.isListening, isTrue);
    });

    test(
      'should stay off when the user changes their mind meanwhile',
      () async {
        await ask('Which stop?');
        await finishTurn('Portas do Sol');

        await pressMic();
        await pressMic();
        await replyFades();

        expect(input.isListening, isFalse);
        expect(assistant.mood, AssistantMood.resting);
      },
    );

    test('should tell how loud it is only while it is on', () async {
      await openAndTalk();
      expect(assistant.isDictating, isTrue);
      expect(assistant.soundLevel.value, isNull);

      await hear(const SoundLevel(0.6));
      expect(assistant.soundLevel.value, 0.6);

      await hear(const Heard('Which stop?'));
      expect(assistant.isDictating, isFalse);
      expect(assistant.soundLevel.value, isNull);
    });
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
          await stack.conversations.upsert(
            Conversation(
              id: id,
              createdAt: stack.clock.now(),
              updatedAt: stack.clock.now().subtract(Duration(hours: index)),
            ),
          );
        }
        await pumpEventQueue();
      }

      Future<void> reopen() async {
        await close();
        await open(resume: true, chat: assistant.lastConversationId);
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
        expect(assistant.chat.activeConversationId, 'lunch');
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
        expect(assistant.chat.activeConversationId, 'lunch');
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
        expect(assistant.isNewChat, isTrue);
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

  group('A screenshot', () {
    test('should be taken whatever Hermes itself may see', () async {
      preferences.stored = defaultAssistantPreferences;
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
      assistant.edited(text);
    }

    test('should wait in their own chat', () async {
      await ask('Which stop?');
      write('And back', attachments: [recorder.clip]);
      assistant.startNewChat();
      expect(assistant.chat.page.draft, isEmpty);
      expect(assistant.chat.page.draftAttachments, isEmpty);
      write('Buy milk');

      assistant.openConversation('conv-1');
      expect(assistant.chat.page.draft, 'And back');
      expect(assistant.chat.page.draftAttachments, [recorder.clip]);
      assistant.openConversation('trip');
      expect(assistant.chat.page.draft, isEmpty);
      await open(resume: true, chat: 'conv-1');
      expect(assistant.chat.page.draft, 'And back');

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
        final answer = Completer<ChatRespondReceipt>();
        stack.gatewayClient.onRespondToPrompt = (_) => answer.future;
        await ask('Plan a trip');
        await prompt(
          ChatPromptKind.question,
          question: ChatQuestionPrompt(question: 'Which city?'),
        );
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

    test('should still have the reply read aloud if they were '
        'dictated', () async {
      preferences.stored = (
        screenAccess: true,
        sendWhenQuiet: false,
        readAloud: true,
        voice: null,
      );
      await openAndTalk();
      await hear(const Heard('Which stop?'));
      assistant
        ..openConversation('trip')
        ..startNewChat();
      await assistant.submit(assistant.chat.page.draft);
      await pumpEventQueue();
      await startTurn();
      await finishTurn('Portas do Sol');
      expect(output.texts, ['Portas do Sol']);
    });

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
    test('should discard words that arrive late', () async {
      await openAndTalk();
      await hear(const HeardPartial('Never'));
      input.emit(const Heard('Never mind'));
      await close();
      expect(sentTexts(), isEmpty);
      expect(assistant.chat.page.draft, 'Never');
      expect(assistant.isOpen, isFalse);
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(platform.renders.last.title, isNull);
    });

    test('should stop the voice', () async {
      await ask('Which stop?');
      await finishTurn('Portas do Sol');
      await close();
      expect(output.isSpeaking, isFalse);
      expect(platform.renders.last.mood, AssistantMood.resting);
    });

    test('should keep the connection until the reply lands', () async {
      await openAndTalk();
      input.emit(const Heard('Which stop?'));
      await Future<void>.delayed(Duration.zero);
      await close();
      expect(assistant.needsConnection, isTrue);
      await startTurn();
      expect(platform.renders.last.mood, AssistantMood.working);
      expect(platform.renders.last.title, 'Which stop?');
      expect(assistant.needsConnection, isTrue);
      await finishTurn('Portas do Sol');
      expect(platform.renders.last.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
      expect(output.texts, isEmpty);
    });

    test('should forget the chat once dismissed', () async {
      await ask('Which stop?');
      await close();
      await android(const AssistantDismissed());
      expect(platform.renders.last.title, isNull);
      await finishTurn('Portas do Sol');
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

    test(
      'should keep the message in the chat and read the late reply',
      () async {
        await goOffline();
        await openAndTalk();
        await hear(const Heard('Still there?'));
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
        expect(output.texts, ['Yes']);
      },
    );

    test('should keep reconnecting for a reply Hermes still owes', () async {
      await ask('Which stop?');
      await close();
      await goOffline();
      expect(assistant.needsConnection, isTrue);
      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'conv-1',
          latestMessageId: 1,
          createdAt: stack.clock.now(),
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
        open: true,
      );
      await ask('What is this?');
      assistant.openConversation('trip');
      await close();
      await goOffline();
      expect(assistant.needsConnection, isTrue);
      expect(assistant.screenConversationId, isNull);

      stack.gatewayClient.syncedConversations = [
        ChatConversationSummary(
          conversationId: 'conv-1',
          latestMessageId: 1,
          createdAt: stack.clock.now(),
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

    test('should turn the words into a draft when the relay is out of '
        'reach', () async {
      await stack.service.disconnect();
      stack.gatewayClient.connectError = const ChatGatewayUnavailableException(
        'No relay',
        reason: ChatUnreachableReason.relay,
      );
      await connect();
      await openAndTalk();
      await hear(const Heard('Remember this'));
      expect(assistant.chat.page.draft, 'Remember this');
      expect(assistant.mood, AssistantMood.resting);
    });

    test('should rest after a refused message and read the reply once '
        'retried', () async {
      stack.gatewayClient.sendError = const ChatSendRejectedException('No');
      await openAndTalk();
      await hear(const Heard('Try this'));
      expect(assistant.mood, AssistantMood.resting);
      expect(assistant.needsConnection, isFalse);
      stack.gatewayClient.sendError = null;
      await assistant.chat.retryOutboxMessage('msg-1');
      await pumpEventQueue();
      expect(assistant.mood, AssistantMood.working);
      await startTurn();
      await finishTurn('Done');
      expect(output.texts, ['Done']);
    });
  });

  group('Looks at the screen', () {
    void androidAllowsScreen({required bool allowed}) => platform.currentState =
        (selected: true, screenAccess: allowed, microphone: true, open: true);

    SharedScreen seen() => (
      image: platform.screen.image,
      app: platform.screen.app,
      elements: null,
    );

    Future<void> look(String id, {String chat = 'conv-1'}) =>
        hermes(ChatScreenRequestEvent(requestId: id, conversationId: chat));

    Future<void> failToLook() => hermes(
      ChatStepEvent(
        conversationId: 'conv-1',
        step: ActivityStep(
          stepId: 'look',
          kind: ActivityStepKind.tool,
          status: ActivityStepStatus.completed,
          timestamp: stack.clock.now(),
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
        preferences.stored = (
          screenAccess: setting,
          sendWhenQuiet: true,
          readAloud: true,
          voice: null,
        );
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

    test('should go on after the sheet closes until Hermes is done', () async {
      await ask('What is this?');
      await close();
      expect(assistant.screenConversationId, 'conv-1');
      await look('look-1');
      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: seen()),
      ]);
      await finishTurn('A tram');
      expect(assistant.screenConversationId, isNull);
      await look('late');
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'late', reason: ScreenCaptureFailure.closed),
      ]);
      expect(platform.captures, 1);
    });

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
          await openAndTalk();
          await hear(const Heard('What is this?'));
          await assistant.sendWords();
          await pumpEventQueue();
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
            timestamp: stack.clock.now(),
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

    test('should end in every chat once the bubble is dismissed', () async {
      await ask('What is this?');
      await ask('And this?');
      await close();
      await android(const AssistantDismissed());
      expect(assistant.screenConversationId, isNull);

      await open(resume: true, chat: 'conv-1');
      expect(assistant.mood, AssistantMood.working);
      expect(assistant.screenConversationId, isNull);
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
        await openAndTalk();
        await hear(const Heard('What is this?'));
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
      await prompt(
        ChatPromptKind.question,
        question: ChatQuestionPrompt(question: 'Which one?'),
      );
      expect(await assistant.submit('The yellow one'), isTrue);
      await hermes(
        ChatPromptClosedEvent(
          conversationId: 'conv-1',
          promptId: 'prompt:1',
          kind: ChatPromptKind.question,
          reason: ChatPromptCloseReason.answered,
          timestamp: stack.clock.now(),
        ),
      );
      expect(assistant.screenConversationId, isNull);
      await close();
      expect(assistant.screenConversationId, isNull);
    });

    test('should last while the user answers a question from Hermes', () async {
      await ask('What is this?');
      await prompt(
        ChatPromptKind.question,
        question: ChatQuestionPrompt(question: 'Which one?'),
      );
      expect(await assistant.submit('The yellow one'), isTrue);
      await hermes(
        ChatPromptClosedEvent(
          conversationId: 'conv-1',
          promptId: 'prompt:1',
          kind: ChatPromptKind.question,
          reason: ChatPromptCloseReason.answered,
          timestamp: stack.clock.now(),
        ),
      );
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

    test('should drop a picture when the bubble is dismissed '
        'meanwhile', () async {
      await ask('What is this?');
      await close();
      final picture = platform.pendingCapture = Completer();
      await look('look-1');
      await android(const AssistantDismissed());
      picture.complete(platform.screen);
      await pumpEventQueue();
      expect(stack.gatewayClient.sharedScreens, isEmpty);
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-1', reason: ScreenCaptureFailure.closed),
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
      preferences.stored = (
        screenAccess: false,
        sendWhenQuiet: true,
        readAloud: true,
        voice: null,
      );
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

    test('should wait for access when Android cannot tell', () async {
      platform.failure = AssistantFailure.failed;
      await open();
      expect(assistant.screenConversationId, isNull);
    });

    test('should offer missing access once per opening', () async {
      androidAllowsScreen(allowed: false);
      await ask('What is this?');
      expect(assistant.problem, isNull);
      await failToLook();
      expect(assistant.problem, AssistantProblem.screenAccess);

      await pressMic();
      await hear(const ListenFailed(ListenFailure.silence));
      await failToLook();
      expect(assistant.problem, isNull);

      await close();
      await open(resume: true);
      expect(assistant.problem, AssistantProblem.screenAccess);
      androidAllowsScreen(allowed: true);
      await assistant.resolveProblem();
      expect(platform.screenAccessRequests, 1);
      expect(assistant.problem, isNull);
      expect(assistant.screenConversationId, 'conv-1');
      expect(input.isListening, isFalse);
    });

    test('should offer missing access when a look that was already running '
        'fails', () async {
      androidAllowsScreen(allowed: false);
      await ask('What is this?');
      await hermes(
        ChatStepEvent(
          conversationId: 'conv-1',
          step: ActivityStep(
            stepId: 'look',
            kind: ActivityStepKind.tool,
            status: ActivityStepStatus.running,
            timestamp: stack.clock.now(),
            toolName: 'look_at_screen',
          ),
        ),
      );
      expect(assistant.problem, isNull);
      var changes = 0;
      assistant.addListener(() => changes++);

      await failToLook();

      expect(assistant.problem, AssistantProblem.screenAccess);
      expect(changes, 1);
    });

    test('should not offer access that is allowed or switched off', () async {
      await ask('What is this?');
      await failToLook();
      expect(assistant.problem, isNull);

      androidAllowsScreen(allowed: false);
      preferences.stored = (
        screenAccess: false,
        sendWhenQuiet: true,
        readAloud: true,
        voice: null,
      );
      await close();
      await open(resume: true);
      expect(assistant.problem, isNull);
    });
  });
}

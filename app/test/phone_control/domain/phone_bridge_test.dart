import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/assistant/domain/assistant_platform.dart';
import 'package:apollo/assistant/domain/chat_shelf.dart';
import 'package:apollo/assistant/domain/speech.dart';
import 'package:apollo/assistant/presentation/assistant_controller.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/phone_control/domain/phone_bridge.dart';
import 'package:apollo/phone_control/domain/phone_control.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/assistant_fakes.dart';
import '../../support/chat_fakes.dart';
import '../../support/phone_control_fakes.dart';
import '../../support/speech_fakes.dart';

const _back = PressKeyAction(PhoneKey.back);
const _home = PressKeyAction(PhoneKey.home);

void main() {
  late TestChatStack stack;
  late FakeAssistantPlatform platform;
  late FakeSpeechInput input;
  late FakeSpeechOutput output;
  late MemoryAssistantPreferencesRepository preferences;
  late FakePhoneControl control;
  late MemoryPhoneControlPreferencesRepository controlPreferences;
  late AssistantController assistant;
  late int lastMessageId;

  Future<void> connect() => stack.service.connect(
    ChatGatewayTarget(
      relayUri: Uri.parse('wss://relay.test'),
      mailboxId: 'mailbox',
      deviceId: 'phone',
      deviceSecret: Uint8List(32),
      pluginPublicKey: Uint8List(32),
    ),
  );

  void androidAllowsScreen({required bool allowed}) => platform.currentState = (
    supported: true,
    selected: true,
    screenAccess: allowed,
    microphone: true,
    open: true,
  );

  setUp(() async {
    stack = await TestChatStack.open();
    platform = FakeAssistantPlatform();
    input = FakeSpeechInput();
    output = FakeSpeechOutput();
    preferences = MemoryAssistantPreferencesRepository(handsFree);
    control = FakePhoneControl(enabled: true);
    controlPreferences = MemoryPhoneControlPreferencesRepository((
      enabled: true,
      confirmSensitive: true,
    ));
    lastMessageId = 0;
    assistant = AssistantController(
      createChat: stack.controller.createView,
      platform: platform,
      input: input,
      output: output,
      recorder: FakeVoiceRecorder(),
      preferences: preferences,
      isPaired: () => true,
      shelf: await ChatShelf.load(MemoryChatShelfRepository()),
      phoneControl: control,
      phoneControlPreferences: controlPreferences,
    );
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

  Future<void> hermes(ChatGatewayEvent event) async {
    stack.gatewayClient.emitEvent(event);
    await pumpEventQueue();
  }

  Future<void> turn(ChatTurnStatus status) {
    final sent = stack.gatewayClient.sentMessages.last;
    return hermes(
      ChatTurnEvent(
        conversationId: sent.conversationId,
        status: status,
        clientMessageId: sent.clientMessageId,
        timestamp: stack.clock.now(),
      ),
    );
  }

  Future<void> say(ChatMessageRole role, String text) {
    final sent = stack.gatewayClient.sentMessages.last;
    return hermes(
      ChatIncomingMessageEvent(
        IncomingChatMessage(
          conversationId: sent.conversationId,
          serverMessageId: ++lastMessageId,
          clientMessageId: role == ChatMessageRole.user
              ? sent.clientMessageId
              : null,
          role: role,
          content: text,
          createdAt: stack.clock.now(),
        ),
      ),
    );
  }

  Future<void> askNext(String text) async {
    expect(await assistant.submit(text), isTrue);
    await pumpEventQueue();
    await say(ChatMessageRole.user, text);
    await turn(ChatTurnStatus.started);
  }

  Future<void> ask(String text) async {
    await android(const AssistantOpened(resume: false));
    await askNext(text);
  }

  Future<void> finish() async {
    await say(ChatMessageRole.assistant, 'Done');
    await turn(ChatTurnStatus.finished);
  }

  void act(String id, PhoneAction? action, {String chat = 'conv-1'}) =>
      stack.gatewayClient.emitEvent(
        ChatPhoneActionEvent(
          requestId: id,
          conversationId: chat,
          action: action,
        ),
      );

  void look(String id, {bool picture = true, bool elements = false}) =>
      stack.gatewayClient.emitEvent(
        ChatScreenRequestEvent(
          requestId: id,
          conversationId: 'conv-1',
          picture: picture,
          elements: elements,
        ),
      );

  Future<void> goOffline() async {
    stack.gatewayClient
      ..connectError = const ChatGatewayUnavailableException('Offline')
      ..emitConnectionState(ChatGatewayConnectionState.disconnected);
    await pumpEventQueue();
  }

  Future<void> comeBack() async {
    stack.gatewayClient
      ..connectError = null
      ..syncedConversations = [
        ChatConversationSummary(
          conversationId: 'conv-1',
          latestMessageId: 1,
          createdAt: stack.clock.now(),
          updatedAt: stack.clock.now(),
        ),
      ];
    await stack.service.reconnectNow();
    await pumpEventQueue();
  }

  Future<void> loseService() async {
    control.change(enabled: false);
    await pumpEventQueue();
  }

  Future<void> switchOff() async {
    await controlPreferences.save((enabled: false, confirmSensitive: true));
    await pumpEventQueue();
  }

  Future<void> pressStop() async {
    unawaited(assistant.stopWork());
    await pumpEventQueue();
  }

  Future<void> dismiss() => android(const AssistantDismissed());

  PhoneReport refused(String id, PhoneControlError error, {String? detail}) => (
    requestId: id,
    error: error,
    app: null,
    target: null,
    elements: null,
    detail: detail,
  );

  PhoneReport done(String id) => (
    requestId: id,
    error: null,
    app: 'Clock',
    target: 'Add alarm',
    elements: '[2] button "Save"',
    detail: null,
  );

  List<PhoneAction> performed() => [
    for (final (:action, task: _, confirmSensitive: _) in control.performed)
      action,
  ];

  group('Phone control', () {
    for (final (:name, :arrange, :offered) in [
      (name: 'everything is on', arrange: () {}, offered: true),
      (
        name: 'Android has not allowed pictures',
        arrange: () => androidAllowsScreen(allowed: false),
        offered: true,
      ),
      (
        name: 'its setting is off',
        arrange: () => controlPreferences.stored = (
          enabled: false,
          confirmSensitive: true,
        ),
        offered: false,
      ),
      (
        name: 'the screen setting is off',
        arrange: () => preferences.stored = (
          screenAccess: false,
          sendWhenQuiet: true,
          readAloud: true,
          voice: null,
        ),
        offered: false,
      ),
      (
        name: 'the service is off',
        arrange: () => control.currentState = (supported: true, enabled: false),
        offered: false,
      ),
      (
        name: 'the phone cannot do it',
        arrange: () => control.currentState = (supported: false, enabled: true),
        offered: false,
      ),
    ]) {
      test('should ${offered ? '' : 'not '}be offered when $name', () async {
        arrange();
        await ask('Set an alarm');

        expect(
          stack.gatewayClient.sentMessages.single.canControlPhone,
          offered,
        );
        expect(assistant.canControlPhone, offered);
      });
    }

    test('should be offered as soon as the user turns it on', () async {
      control.currentState = (supported: true, enabled: false);
      controlPreferences.stored = (enabled: false, confirmSensitive: true);
      await ask('Set an alarm');
      expect(assistant.canControlPhone, isFalse);

      await controlPreferences.save((enabled: true, confirmSensitive: true));
      await pumpEventQueue();
      expect(assistant.canControlPhone, isFalse);
      control.change(enabled: true);
      await pumpEventQueue();
      expect(assistant.canControlPhone, isTrue);

      await loseService();
      expect(assistant.canControlPhone, isFalse);
      expect(assistant.screenConversationId, 'conv-1');
    });

    test('should end with the question', () async {
      await ask('Set an alarm');
      await finish();
      expect(assistant.canControlPhone, isFalse);
      expect(control.ends, 0);
    });
  });

  group('Looks with elements', () {
    Uint8List picture() => platform.screen.image;

    test('should never be sent to Hermes unasked', () async {
      await ask('What is this?');
      look('look-1');
      await pumpEventQueue();

      expect(control.describedTasks, isEmpty);
      expect(stack.gatewayClient.sharedScreens, [
        (
          requestId: 'look-1',
          screen: (image: picture(), app: 'Chrome', elements: null),
        ),
      ]);
    });

    test('should share both halves', () async {
      await ask('What is this?');
      look('look-1', elements: true);
      await pumpEventQueue();

      expect(control.describedTasks, ['msg-1']);
      expect(stack.gatewayClient.sharedScreens, [
        (
          requestId: 'look-1',
          screen: (
            image: picture(),
            app: 'Chrome',
            elements: '[1] button "Add alarm"',
          ),
        ),
      ]);
    });

    test('should take the picture without waiting for the elements', () async {
      final elements = control.pendingDescription = Completer();
      await ask('What is this?');
      look('look-1', elements: true);
      await pumpEventQueue();
      expect(platform.captures, 1);

      elements.complete(control.description);
      await pumpEventQueue();
      expect(stack.gatewayClient.sharedScreens, hasLength(1));
    });

    test('should take no picture when only elements are wanted', () async {
      androidAllowsScreen(allowed: false);
      await ask('What is this?');
      look('look-1', picture: false, elements: true);
      await pumpEventQueue();

      expect(platform.captures, 0);
      expect(stack.gatewayClient.sharedScreens, [
        (
          requestId: 'look-1',
          screen: (
            image: null,
            app: 'Clock',
            elements: '[1] button "Add alarm"',
          ),
        ),
      ]);
    });

    test('should do without a picture Android refuses', () async {
      androidAllowsScreen(allowed: false);
      await ask('What is this?');
      look('look-1', elements: true);
      platform.captureFailure = ScreenCaptureFailure.blocked;
      await pumpEventQueue();
      androidAllowsScreen(allowed: true);
      look('look-2', elements: true);
      await pumpEventQueue();

      const elementsOnly = (
        image: null,
        app: 'Clock',
        elements: '[1] button "Add alarm"',
      );
      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: elementsOnly),
        (requestId: 'look-2', screen: elementsOnly),
      ]);
      expect(platform.captures, 1);
    });

    test('should do without elements that cannot be read', () async {
      await ask('What is this?');
      control.descriptionFailure = const PhoneControlFailure(
        PhoneControlError.failed,
      );
      look('look-1', elements: true);
      await pumpEventQueue();
      control
        ..descriptionFailure = null
        ..description = null;
      look('look-2', elements: true);
      await pumpEventQueue();

      final pictureOnly = (image: picture(), app: 'Chrome', elements: null);
      expect(stack.gatewayClient.sharedScreens, [
        (requestId: 'look-1', screen: pictureOnly),
        (requestId: 'look-2', screen: pictureOnly),
      ]);
    });

    test('should say why there is no picture when both are missing', () async {
      await ask('What is this?');
      control.description = null;
      platform.captureFailure = ScreenCaptureFailure.blocked;
      look('both', elements: true);
      look('elements', picture: false, elements: true);
      await pumpEventQueue();

      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'both', reason: ScreenCaptureFailure.blocked),
        (requestId: 'elements', reason: ScreenCaptureFailure.failed),
      ]);
    });

    test('should read no elements while control is off', () async {
      await ask('What is this?');
      await switchOff();
      look('both', elements: true);
      look('elements', picture: false, elements: true);
      await pumpEventQueue();

      expect(control.describedTasks, isEmpty);
      expect(stack.gatewayClient.sharedScreens, [
        (
          requestId: 'both',
          screen: (image: picture(), app: 'Chrome', elements: null),
        ),
      ]);
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'elements', reason: ScreenCaptureFailure.denied),
      ]);
    });

    test('should drop elements when control is turned off meanwhile', () async {
      await ask('What is this?');
      final elements = control.pendingDescription = Completer();
      look('look-1', elements: true);
      await pumpEventQueue();
      await switchOff();
      elements.complete(control.description);
      await pumpEventQueue();

      expect(stack.gatewayClient.sharedScreens, [
        (
          requestId: 'look-1',
          screen: (image: picture(), app: 'Chrome', elements: null),
        ),
      ]);
    });

    test('should share nothing once the bubble is dismissed', () async {
      await ask('What is this?');
      final elements = control.pendingDescription = Completer();
      look('look-1', elements: true);
      await pumpEventQueue();
      await dismiss();
      elements.complete(control.description);
      await pumpEventQueue();

      expect(stack.gatewayClient.sharedScreens, isEmpty);
      expect(stack.gatewayClient.refusedScreens, [
        (requestId: 'look-1', reason: ScreenCaptureFailure.closed),
      ]);
    });
  });

  group('Actions', () {
    test('should be done one at a time and in order', () async {
      await ask('Set an alarm');
      final first = control.pendingAction = Completer();
      act('a', _back);
      act('b', _home);
      await pumpEventQueue();
      expect(performed(), [_back]);

      first.complete(control.result);
      await pumpEventQueue();
      expect(performed(), [_back, _home]);
      expect(stack.gatewayClient.phoneReports, [done('a'), done('b')]);
    });

    test('should be done before a look that came after them', () async {
      await ask('Set an alarm');
      final first = control.pendingAction = Completer();
      act('a', _back);
      look('look-1', elements: true);
      await pumpEventQueue();
      expect(control.describedTasks, isEmpty);
      expect(platform.captures, 0);

      first.complete(control.result);
      await pumpEventQueue();
      expect(control.describedTasks, ['msg-1']);
      expect(stack.gatewayClient.sharedScreens, hasLength(1));
    });

    test('should pass on what the user wants to be asked about', () async {
      await ask('Set an alarm');
      act('a', _back);
      await pumpEventQueue();
      controlPreferences.stored = (enabled: true, confirmSensitive: false);
      act('b', _back);
      await pumpEventQueue();

      expect(
        [for (final done in control.performed) done.confirmSensitive],
        [true, false],
      );
    });

    test('should belong to the question that Hermes works on', () async {
      await ask('Set an alarm');
      act('a', _back);
      act('b', _back);
      await pumpEventQueue();
      await finish();
      await askNext('And another');
      act('c', _back);
      await pumpEventQueue();

      expect(
        [for (final done in control.performed) done.task],
        ['msg-1', 'msg-1', 'msg-2'],
      );
      expect(control.ends, 1);
    });

    test('should be refused when Apollo cannot read them', () async {
      await ask('Set an alarm');
      act('a', null);
      await pumpEventQueue();

      expect(control.performed, isEmpty);
      expect(stack.gatewayClient.phoneReports, [
        refused(
          'a',
          PhoneControlError.failed,
          detail: 'Apollo can’t read this action.',
        ),
      ]);
    });

    test('should be refused for another chat', () async {
      await ask('Set an alarm');
      act('a', _back, chat: 'trip');
      await pumpEventQueue();

      expect(control.performed, isEmpty);
      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.closed),
      ]);
    });

    test('should be refused after the question', () async {
      await ask('Set an alarm');
      await finish();
      act('a', _back);
      await pumpEventQueue();

      expect(control.performed, isEmpty);
      expect(control.ends, 0);
      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.closed),
      ]);
    });

    test('should be refused while control is off', () async {
      controlPreferences.stored = (enabled: false, confirmSensitive: true);
      await ask('Set an alarm');
      act('a', _back);
      await pumpEventQueue();

      expect(control.performed, isEmpty);
      expect(control.ends, 0);
      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.off),
      ]);
    });

    test('should be refused once the screen setting is off', () async {
      await ask('Set an alarm');
      preferences.stored = (
        screenAccess: false,
        sendWhenQuiet: true,
        readAloud: true,
        voice: null,
      );
      act('a', _back);
      await pumpEventQueue();

      expect(control.performed, isEmpty);
      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.off),
      ]);
    });

    test('should go on after an answer that was lost', () async {
      await ask('Set an alarm');
      stack.gatewayClient.reportError = const ChatGatewayUnavailableException(
        'Connection lost',
      );
      act('a', _back);
      await pumpEventQueue();
      stack.gatewayClient.reportError = null;
      act('b', _back);
      await pumpEventQueue();

      expect(stack.gatewayClient.phoneReports, [done('b')]);
    });
  });

  group('The control session', () {
    for (final (:name, :end, :reason) in [
      (
        name: 'the question is stopped',
        end: pressStop,
        reason: PhoneControlError.closed,
      ),
      (name: 'Hermes finishes', end: finish, reason: PhoneControlError.closed),
      (
        name: 'the bubble is dismissed',
        end: dismiss,
        reason: PhoneControlError.closed,
      ),
      (
        name: 'the connection is lost',
        end: goOffline,
        reason: PhoneControlError.closed,
      ),
      (
        name: 'the setting is turned off',
        end: switchOff,
        reason: PhoneControlError.off,
      ),
      (
        name: 'the service is turned off',
        end: loseService,
        reason: PhoneControlError.off,
      ),
    ]) {
      test('should end once when $name', () async {
        await ask('Set an alarm');
        act('a', _back);
        await pumpEventQueue();
        expect(control.ends, 0);

        await end();
        expect(control.ends, 1);
      });

      test('should end at a prompt, and nothing queued be done, when '
          '$name', () async {
        await ask('Set an alarm');
        control.pendingAction = Completer();
        act('a', _back);
        act('b', _home);
        await pumpEventQueue();
        int? answersBeforeWithdrawing;
        assistant.addListener(() {
          if (assistant.canControlPhone) return;
          answersBeforeWithdrawing ??= stack.gatewayClient.phoneReports.length;
        });

        await end();

        expect(control.ends, 1);
        expect(performed(), [_back]);
        expect(stack.gatewayClient.phoneReports, [
          refused('a', reason),
          refused('b', reason),
        ]);
        expect(answersBeforeWithdrawing, 2);
        expect(assistant.isScreenInUse, isFalse);
      });
    }

    for (final (:name, :end) in [
      (name: 'the question is stopped', end: pressStop),
      (name: 'Hermes finishes', end: finish),
      (name: 'the bubble is dismissed', end: dismiss),
      (name: 'the connection is lost', end: goOffline),
      (name: 'the setting is turned off', end: switchOff),
      (name: 'the service is turned off', end: loseService),
    ]) {
      test('should end once after only reading elements when $name', () async {
        await ask('What is this?');
        look('look-1', elements: true);
        look('look-2', picture: false, elements: true);
        await pumpEventQueue();
        expect(control.ends, 0);

        await end();
        expect(control.ends, 1);
      });
    }

    test('should be shared by looks and actions for a question', () async {
      await ask('Set an alarm');
      look('look-1', elements: true);
      act('a', _back);
      look('look-2', elements: true);
      await pumpEventQueue();
      expect(control.ends, 0);

      await finish();
      expect(control.ends, 1);
    });

    test('should not start with a look that reads no elements', () async {
      await ask('What is this?');
      look('picture');
      await pumpEventQueue();
      await switchOff();
      look('off', elements: true);
      await pumpEventQueue();
      await finish();

      expect(stack.gatewayClient.sharedScreens, hasLength(2));
      expect(control.ends, 0);
    });

    test('should not deny an action that may have been done', () async {
      await ask('Set an alarm');
      control
        ..pendingAction = Completer()
        ..endedWith = PhoneControlError.interrupted;
      act('a', _back);
      await pumpEventQueue();
      await dismiss();

      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.interrupted),
      ]);
    });

    test('should not show the screen after an action that outlived '
        'it', () async {
      await ask('Set an alarm');
      final action = Completer<PhoneActionResult>();
      control.pendingAction = action;
      act('a', _back);
      await pumpEventQueue();
      control.pendingAction = null;
      await dismiss();
      action.complete(control.result);
      await pumpEventQueue();

      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.interrupted),
      ]);
    });

    test('should not pick up old requests after reconnecting', () async {
      await ask('Set an alarm');
      final elements = control.pendingDescription = Completer();
      look('look-1', elements: true);
      act('a', _back);
      await pumpEventQueue();
      await goOffline();
      await comeBack();
      await turn(ChatTurnStatus.started);
      elements.complete(control.description);
      await pumpEventQueue();
      expect(control.performed, isEmpty);

      act('b', _home);
      await pumpEventQueue();
      expect(performed(), [_home]);
    });

    test('should not pick up old requests after control was off', () async {
      await ask('Set an alarm');
      final picture = platform.pendingCapture = Completer();
      look('look-1');
      act('a', _back);
      await pumpEventQueue();
      await loseService();
      control.change(enabled: true);
      await pumpEventQueue();
      picture.complete(platform.screen);
      await pumpEventQueue();

      expect(control.performed, isEmpty);
      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.off),
      ]);
      expect(stack.gatewayClient.sharedScreens, hasLength(1));
    });

    test('should go on while the user reads another chat', () async {
      await ask('Set an alarm');
      control.pendingAction = Completer();
      act('a', _back);
      await pumpEventQueue();
      assistant.openConversation('trip');
      await pumpEventQueue();

      expect(control.ends, 0);
      expect(assistant.canControlPhone, isTrue);
    });

    test('should end when the user asks in another chat', () async {
      await ask('Set an alarm');
      control.pendingAction = Completer();
      act('a', _back);
      await pumpEventQueue();
      await ask('What about this?');

      expect(control.ends, 1);
      expect(stack.gatewayClient.phoneReports, [
        refused('a', PhoneControlError.closed),
      ]);
      expect(assistant.screenConversationId, isNot('conv-1'));
    });

    test('should end before Hermes is told to stop for a new '
        'question', () async {
      await ask('Set an alarm');
      control.pendingAction = Completer();
      act('a', _back);
      await pumpEventQueue();
      final stop = stack.gatewayClient.pendingStopCompleter = Completer();
      unawaited(assistant.submit('No, a timer'));
      await pumpEventQueue();
      expect(control.ends, 1);

      act('b', _home);
      await pumpEventQueue();
      expect(performed(), [_back]);
      stop.complete(ChatStopReceipt(conversationId: 'conv-1', stopped: true));
      await pumpEventQueue();
    });

    test('should outlast the sheet that an action hides', () async {
      await ask('Set an alarm');
      final action = control.pendingAction = Completer();
      unawaited(assistant.talk());
      await pumpEventQueue();
      input.emit(const HeardPartial('And then'));
      act('a', _back);
      await pumpEventQueue();
      await android(const AssistantClosed());

      expect(input.isListening, isFalse);
      expect(assistant.chat.page.draft, 'And then');
      expect(stack.gatewayClient.stopRequests, isEmpty);
      expect(control.ends, 0);

      action.complete(control.result);
      await pumpEventQueue();
      expect(stack.gatewayClient.phoneReports, [done('a')]);
      await finish();
      expect(control.ends, 1);
      expect(output.texts, isEmpty);
    });
  });

  group('PhoneBridge', () {
    late _FakePhoneRequests requests;

    PhoneBridge startBridge({Future<void> Function()? loadScreenAccess}) {
      requests = _FakePhoneRequests();
      return PhoneBridge(
        requests: requests,
        control: control,
        preferences: controlPreferences,
        capture: platform.capture,
        currentTask: () => (id: 'msg-1', conversationId: 'trip'),
        screenAccess: () => (isWanted: true, isAllowed: true),
        loadScreenAccess: loadScreenAccess ?? () async {},
        onChanged: () {},
      );
    }

    testWidgets('should not do what waited until Hermes may have given '
        'up', (tester) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      final first = control.pendingAction = Completer();
      requests
        ..act('a', _back)
        ..act('b', _home);
      await tester.pump();
      await tester.pump(maxPhoneQueueTime);
      first.complete(control.result);
      await tester.pump();

      expect(performed(), [_back]);
      expect(requests.answers, [('a', null), ('b', PhoneControlError.expired)]);
    });

    testWidgets('should go on after an action that Android never '
        'answers', (tester) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      control.pendingAction = Completer();
      requests.act('a', _back);
      await tester.pump();
      await tester.pump(maxPhoneRequestTime - const Duration(seconds: 1));
      requests.act('b', _home);
      await tester.pump();
      expect(control.ends, 0);
      expect(requests.answers, isEmpty);

      await tester.pump(const Duration(seconds: 1));

      expect(control.ends, 1);
      expect(performed(), [_back, _home]);
      expect(requests.answers, [
        ('a', PhoneControlError.interrupted),
        ('b', null),
      ]);
      expect(phone.isAnswering, isFalse);
    });

    testWidgets('should count the time in the queue towards the '
        'deadline', (tester) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      const queued = Duration(seconds: 20);
      final first = control.pendingAction = Completer();
      requests
        ..act('a', _back)
        ..act('b', _home);
      await tester.pump();
      await tester.pump(queued);
      control.pendingAction = Completer();
      first.complete(control.result);
      await tester.pump();
      expect(performed(), [_back, _home]);

      await tester.pump(maxPhoneRequestTime - queued);

      expect(requests.answers, [
        ('a', null),
        ('b', PhoneControlError.interrupted),
      ]);
    });

    testWidgets('should never do an action that was held up until Hermes gave '
        'up', (tester) async {
      final access = Completer<void>();
      final phone = startBridge(loadScreenAccess: () => access.future);
      addTearDown(phone.dispose);
      requests.act('a', _back);
      await tester.pump();
      await tester.pump(maxPhoneRequestTime);
      access.complete();
      await tester.pump();

      expect(performed(), isEmpty);
      expect(control.ends, 0);
      expect(requests.answers, [('a', PhoneControlError.expired)]);
    });

    testWidgets('should do without elements that never come', (tester) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      control.pendingDescription = Completer();
      requests.look('look-1');
      await tester.pump();
      expect(requests.screens, isEmpty);

      await tester.pump(maxPhoneReadTime);

      expect(requests.screens, [
        (
          'look-1',
          (image: platform.screen.image, app: 'Chrome', elements: null),
        ),
      ]);
    });

    testWidgets('should do without a picture that never comes', (tester) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      platform.pendingCapture = Completer();
      requests.look('look-1');
      await tester.pump();
      await tester.pump(maxPhoneReadTime);
      control.description = null;
      requests.look('look-2');
      await tester.pump();
      await tester.pump(maxPhoneReadTime);

      expect(requests.screens, [
        (
          'look-1',
          (image: null, app: 'Clock', elements: '[1] button "Add alarm"'),
        ),
      ]);
      expect(requests.refusals, [('look-2', ScreenCaptureFailure.failed)]);
    });

    testWidgets('should still take a picture when Android never tells whether '
        'control is on', (tester) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      await tester.pump();
      control.slowStates.add(Completer<PhoneControlState>().future);
      requests.look('look-1');
      await tester.pump();
      await tester.pump(maxPhoneReadTime);

      expect(requests.screens, [
        (
          'look-1',
          (image: platform.screen.image, app: 'Chrome', elements: null),
        ),
      ]);
    });

    testWidgets('should go on after a reply that never arrives', (
      tester,
    ) async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      requests
        ..arrival = (() => Completer<bool>().future)
        ..act('a', _back);
      await tester.pump();
      requests
        ..arrival = null
        ..act('b', _home);
      await tester.pump();
      expect(performed(), [_back]);

      await tester.pump(maxPhoneReplyTime - const Duration(seconds: 1));
      expect(performed(), [_back]);
      requests.act('c', _home);
      await tester.pump(const Duration(seconds: 1));

      expect(requests.answers.last, ('c', null));
      expect(phone.isAnswering, isFalse);
    });

    test('should answer and go on when the settings cannot be '
        'loaded', () async {
      var loads = 0;
      final phone = startBridge(
        loadScreenAccess: () async {
          if (loads++ == 0) throw Exception('Storage is gone');
        },
      );
      addTearDown(phone.dispose);
      requests
        ..act('a', _back)
        ..act('b', _home);
      await pumpEventQueue();

      expect(performed(), [_home]);
      expect(requests.answers, [('a', PhoneControlError.failed), ('b', null)]);
    });

    test('should go on after a bug, without hiding it', () async {
      final errors = <Object>[];
      await runZonedGuarded(() async {
        final phone = startBridge();
        addTearDown(phone.dispose);
        requests
          ..arrival = (() async => throw StateError('A bug'))
          ..act('a', _back);
        await pumpEventQueue();
        requests
          ..arrival = null
          ..act('b', _home);
        await pumpEventQueue();
      }, (error, _) => errors.add(error));

      expect(errors, [isA<StateError>()]);
      expect(performed(), [_back, _home]);
      expect(requests.answers, [('a', null), ('b', null)]);
    });

    test('should end at once when the connection drops for a moment', () async {
      final phone = startBridge();
      addTearDown(phone.dispose);
      control.pendingAction = Completer();
      requests
        ..act('a', _back)
        ..act('b', _home);
      await pumpEventQueue();
      requests.loseConnection();
      expect(control.ends, 1);
      requests.act('c', _home);
      await pumpEventQueue();

      expect(performed(), [_back, _home]);
      expect(requests.answers, [
        ('a', PhoneControlError.closed),
        ('b', PhoneControlError.closed),
        ('c', null),
      ]);
    });

    test('should end the session it started when disposed', () async {
      final phone = startBridge();
      requests.act('a', _back);
      await pumpEventQueue();
      expect(control.ends, 0);

      phone.dispose();
      expect(control.ends, 1);
    });
  });
}

final class _FakePhoneRequests implements PhoneRequests {
  final _requests = StreamController<ChatPhoneRequestEvent>.broadcast(
    sync: true,
  );
  final _losses = StreamController<void>.broadcast(sync: true);
  final List<(String, PhoneControlError?)> answers = [];
  final List<(String, SharedScreen)> screens = [];
  final List<(String, ScreenCaptureFailure)> refusals = [];

  /// Completes when a reply reaches Hermes, or null for at once.
  Future<bool> Function()? arrival;

  void loseConnection() => _losses.add(null);

  void act(String id, PhoneAction action) => _requests.add(
    ChatPhoneActionEvent(requestId: id, conversationId: 'trip', action: action),
  );

  void look(String id) => _requests.add(
    ChatScreenRequestEvent(
      requestId: id,
      conversationId: 'trip',
      elements: true,
    ),
  );

  @override
  Stream<ChatPhoneRequestEvent> get phoneRequests => _requests.stream;

  @override
  Stream<void> get connectionLosses => _losses.stream;

  @override
  Future<bool> shareScreen(String requestId, SharedScreen screen) {
    screens.add((requestId, screen));
    return _arrive();
  }

  @override
  Future<bool> refuseScreen(String requestId, ScreenCaptureFailure reason) {
    refusals.add((requestId, reason));
    return _arrive();
  }

  @override
  Future<bool> reportPhoneAction(String requestId, PhoneActionResult result) {
    answers.add((requestId, null));
    return _arrive();
  }

  @override
  Future<bool> reportPhoneFailure(
    String requestId,
    PhoneControlFailure failure,
  ) {
    answers.add((requestId, failure.error));
    return _arrive();
  }

  Future<bool> _arrive() async => await arrival?.call() ?? true;
}

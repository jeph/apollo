import 'dart:async';
import 'dart:ui';

import 'package:apollo/app.dart';
import 'package:apollo/appearance/presentation/appearance_controller.dart';
import 'package:apollo/chat/domain/chat_exceptions.dart';
import 'package:apollo/chat/domain/chat_ports.dart';
import 'package:apollo/chat/domain/chat_prompt_models.dart';
import 'package:apollo/config/domain/app_config.dart';
import 'package:apollo/config/domain/app_environment.dart';
import 'package:apollo/inbox/domain/inbox_card.dart';
import 'package:apollo/notifications/data/push_consent.dart';
import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/domain/push_binding.dart';
import 'package:apollo/notifications/domain/push_installation.dart';
import 'package:apollo/notifications/domain/push_messaging.dart';
import 'package:apollo/notifications/domain/push_service.dart';
import 'package:apollo/pairing/presentation/pairing_controller.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter/widgets.dart' show Placeholder, Widget;
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/in_memory_shared_preferences_async.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_async_platform_interface.dart';

import '../support/appearance_fakes.dart';
import '../support/chat_fakes.dart';
import '../support/chat_widget_helpers.dart';
import '../support/pairing_fakes.dart';

const _fid = 'cABCDEFGHIJKLMNOPQRSTU';
const _next = 'dABCDEFGHIJKLMNOPQRSTU';
const _pairing = 'moItc71fDGDuj0ea-hr0hO4C_EGFccLYMfduD_42ubY';
const _otherPairing = 'JpdxBE6-eXXCFU7hURvawhluDI9_QJXSD2oQuL7nnfw';
const _fingerprint = 'M0ltn1JzqqcxECIbSEWm4dR96kreDeEafWno3_AH3tQ';
const _id = 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA';
const _answer = 'BBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBBE';
const _binding = '0vZ1EEQSNSnPMVDmVoDLA2B-4cUJrJwxEArRuy0aufw';
const ({String binding, String challenge, String requestId}) _challenge = (
  requestId: _id,
  challenge: _answer,
  binding: _binding,
);
const ({String destination, String pairing}) _inbox = (
  pairing: _pairing,
  destination: 'inbox',
);

final class _Messaging implements PushMessaging {
  final registrations = StreamController<String>.broadcast();
  final retirements = StreamController<String>.broadcast();
  final taps = StreamController<PushTap>.broadcast();
  final requests = StreamController<PushChallenge>.broadcast();
  final readUpdates = StreamController<PushRead>.broadcast();
  final replies = <String, int>{};
  final waiting = <String>{};
  bool enabled = true;
  bool offline = false;
  bool reuse = false;
  int prompts = 0;
  int clears = 0;
  String fid = _fid;
  Future<bool>? permission;
  Future<void>? registering;
  Future<void>? deleting;
  final changes = <String>[];
  Future<PushTap?> initial = Future.value();

  @override
  bool autoInitEnabled = false;
  @override
  Stream<String> get registered => registrations.stream;
  @override
  Stream<String> get unregistered => retirements.stream;
  @override
  Stream<PushChallenge> get challenges => requests.stream;
  @override
  Stream<PushTap> get opened => taps.stream;
  @override
  Stream<PushRead> get reads => readUpdates.stream;
  @override
  Future<void> dismissRead(String pairing, Map<String, int> reads) async {
    if (pairing != _pairing) return;
    replies.removeWhere((id, message) => (reads[id] ?? 0) >= message);
  }

  @override
  Future<void> dismissAnswered(String pairing, Set<String> unanswered) async {
    if (pairing == _pairing) waiting.retainAll(unanswered);
  }

  @override
  Future<PushTap?> initialDestination() => initial;
  @override
  Future<bool> requestPermission() async {
    prompts++;
    return await permission ?? enabled;
  }

  @override
  Future<bool> isEnabled() async => enabled;
  @override
  Future<String> installationId() async => fid;
  @override
  Future<void> register() async {
    autoInitEnabled = true;
    changes.add('register $fid');
    await registering;
    registrations.add(fid);
  }

  @override
  Future<void> clearNotifications() async => clears++;

  @override
  Future<void> disable() async {
    autoInitEnabled = false;
    await deleting;
    if (offline) throw const MessagingUnavailable();
    changes.add('delete $fid');
    retirements.add(fid);
    if (!reuse) fid = _next;
  }

  Future<void> dispose() async {
    await taps.close();
    await registrations.close();
    await retirements.close();
    await requests.close();
    await readUpdates.close();
  }
}

void main() {
  group('Notification taps', () {
    test('should accept only a matching destination and known kind', () {
      String? route(String kind, Object? id) =>
          pushDestination({'kind': kind, 'conversation_id': id});
      for (final kind in [
        'reply',
        'waiting',
        'failure',
        'question_timeout',
        'approval_timeout',
      ]) {
        expect(route(kind, 'a.B-2_3'), 'a.B-2_3');
        for (final id in ['inbox', 'a..b', '東京', 'a' * 129, null, 123]) {
          expect(route(kind, id), isNull);
        }
      }
      expect(route('unknown', 'trip'), isNull);
      expect(route('inbox', 'trip'), isNull);
      expect(route('inbox', 'inbox'), 'inbox');
    });
  });

  group('Push data', () {
    test('should separate silent data from notification navigation', () {
      const challenge = {
        'push_request': _id,
        'challenge': _answer,
        'binding': _binding,
      };
      const message = {
        'kind': 'inbox',
        'conversation_id': 'inbox',
        'pairing': _pairing,
      };
      expect(pushChallenge(challenge), _challenge);
      expect(pushTap(challenge), isNull);
      expect(pushTap(message), _inbox);
      expect(pushTap({...message, 'pairing': null}), isNull);
      expect(pushChallenge({...challenge, ...message}), isNull);
      expect(pushTap({...challenge, ...message}), isNull);
    });
  });

  group('Push registration', () {
    setUp(usePhoneSize);
    final gateway = buildTestPairedGateway();
    final binding = PushBinding(CryptographySha256Digest());
    late _Messaging messaging;
    late TestChatStack stack;
    late PushService push;
    late PushConsent consent;
    late FakeChatGatewayClient client;
    late Widget Function(Future<PushService?>) buildApp;
    String? revoked;

    setUp(() async {
      stack = await TestChatStack.open();
      client = stack.gatewayClient;
      messaging = _Messaging();
      SharedPreferencesAsyncPlatform.instance =
          InMemorySharedPreferencesAsync.empty();
      consent = PushConsent(SharedPreferencesAsync());
      revoked = null;
    });

    tearDown(() async {
      push.dispose();
      await stack.dispose();
      await messaging.dispose();
    });

    Future<PushService> createService(WidgetTester tester) async {
      var request = 0;
      return PushService(
        installation: PushInstallation(
          messaging: messaging,
          binding: binding,
          state: await consent.load(),
          save: consent.save,
        ),
        client: client,
        chat: stack.service,
        now: tester.binding.clock.now,
        newRequestId: () => request++ == 0 ? _id : _answer,
        unregister: (old) async {
          revoked = old.deviceId;
          throw const ChatGatewayUnavailableException('offline');
        },
      );
    }

    Future<void> launch(
      WidgetTester tester, {
      bool paired = true,
      String pairingId = _pairing,
      Completer<PushService?>? ready,
    }) async {
      if (paired) {
        await consent.save(PushState(pairing: pairingId, active: _fingerprint));
      }
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      push = await createService(tester);
      await push.restore(paired ? gateway : null);
      final pairing = PairingController(
        service: buildTestPairingService(),
        initialState: paired ? PairingReady(gateway) : PairingSuccess(gateway),
      );
      final appearance = AppearanceController(
        repository: MemoryAppearanceRepository(),
      );
      addTearDown(appearance.dispose);
      addTearDown(pairing.dispose);
      buildApp = (push) => ApolloApp(
        config: AppConfig.forEnvironment(
          AppEnvironment.dev,
          isReleaseMode: false,
        ),
        appearanceController: appearance,
        pairingController: pairing,
        chatController: stack.controller,
        push: push,
        scannerViewBuilder: (_, _) => const Placeholder(),
      );
      await tester.pumpWidget(
        buildApp(ready?.future ?? Future.syncValue(push)),
      );
      await settleLiveStreams(tester);
      if (paired) return;
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
    }

    Future<void> choose(WidgetTester tester, String label) async {
      await launch(tester, paired: false);
      final button = find.text(label);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await settleLiveStreams(tester);
    }

    ChatConversationSummary summary(int? read) => ChatConversationSummary(
      conversationId: 'trip',
      latestMessageId: 43,
      lastReadMessageId: read,
      createdAt: stack.clock.now(),
      updatedAt: stack.clock.now(),
    );

    InboxCard card(int id, {bool read = false}) => InboxCard(
      cardId: id,
      title: null,
      content: 'Report $id',
      createdAt: stack.clock.now(),
      isRead: read,
      conversationId: null,
    );

    ChatActivePrompt prompt(String chat, ChatPromptKind kind) =>
        ChatActivePrompt(
          promptId: 'prompt:$chat',
          conversationId: chat,
          kind: kind,
          timestamp: stack.clock.now(),
        );

    testWidgets('should take back a prompt answered on another device', (
      tester,
    ) async {
      client.syncedPrompts = [
        prompt('trip', ChatPromptKind.approval),
        prompt('home', ChatPromptKind.question),
      ];
      await launch(tester);
      messaging.waiting.addAll({'trip', 'home'});
      client.emitEvent(
        ChatPromptClosedEvent(
          promptId: 'prompt:trip',
          conversationId: 'trip',
          kind: ChatPromptKind.approval,
          reason: ChatPromptCloseReason.answered,
          timestamp: stack.clock.now(),
        ),
      );
      await settleLiveStreams(tester);
      expect(messaging.waiting, {'home'});
    });

    testWidgets('should keep a prompt until Apollo knows it has an answer', (
      tester,
    ) async {
      client
        ..syncedPrompts = [prompt('trip', ChatPromptKind.approval)]
        ..pendingConnect = Completer<void>();
      messaging.waiting.addAll({'trip', 'home'});
      await launch(tester);
      expect(messaging.waiting, {'trip', 'home'});
      client.pendingConnect!.complete();
      await settleLiveStreams(tester);
      expect(messaging.waiting, {'trip'});
      await tester.runAsync(stack.service.disconnect);
      await settleLiveStreams(tester);
      expect(messaging.waiting, {'trip'});
    });

    testWidgets('should take back a late alert for an answered prompt', (
      tester,
    ) async {
      await launch(tester);
      push.setForeground(active: false);
      messaging.waiting.add('trip');
      push.setForeground(active: true);
      await settleLiveStreams(tester);
      expect(messaging.waiting, isEmpty);
    });

    testWidgets('should dismiss an Inbox alert while offline', (tester) async {
      client.syncedInbox = [card(8)];
      await launch(tester);
      await tester.runAsync(stack.service.disconnect);
      messaging.replies.addAll({'inbox': 8, 'trip': 8});
      await tester.runAsync(() => stack.service.markInboxRead(8));
      await settleLiveStreams(tester);
      expect(messaging.replies, {'trip': 8});
      expect(client.readInboxThroughIds, isEmpty);
    });

    testWidgets('should preserve a newer card until its desktop read arrives', (
      tester,
    ) async {
      client.syncedInbox = [card(7, read: true), card(8), card(9, read: true)];
      messaging.replies['inbox'] = 8;
      await launch(tester);
      expect(messaging.replies, {'inbox': 8});
      client.emitEvent(ChatInboxEvent(card: card(8, read: true)));
      await settleLiveStreams(tester);
      expect(messaging.replies, isEmpty);
    });

    testWidgets('should reconcile Inbox alerts at startup, sync and resume', (
      tester,
    ) async {
      await tester.runAsync(
        () => stack.localStore.upsertInboxCards([card(7, read: true)]),
      );
      client.pendingConnect = Completer<void>();
      messaging.replies['inbox'] = 7;
      await launch(tester);
      expect(messaging.replies, isEmpty);
      messaging.replies['inbox'] = 8;
      client.syncedInbox = [card(8, read: true), card(9)];
      client.pendingConnect!.complete();
      await settleLiveStreams(tester);
      expect(messaging.replies, isEmpty);
      push.setForeground(active: false);
      messaging.replies['inbox'] = 8;
      push.setForeground(active: true);
      await settleLiveStreams(tester);
      expect(messaging.replies, isEmpty);
    });

    testWidgets('should dismiss a reply on a local read even while offline', (
      tester,
    ) async {
      client.syncedConversations = [summary(null)];
      await launch(tester);
      await tester.runAsync(stack.service.disconnect);
      messaging.replies['trip'] = 43;
      await tester.runAsync(() => stack.service.markRead('trip', 43));
      await settleLiveStreams(tester);
      expect(messaging.replies, isEmpty);
      expect(client.conversationReads, isEmpty);
    });

    testWidgets('should clear a cached read at startup before connecting', (
      tester,
    ) async {
      await tester.runAsync(
        () => stack.localStore.reconcileSyncedConversations([summary(42)]),
      );
      client.pendingConnect = Completer<void>();
      messaging.replies['trip'] = 42;
      await launch(tester);
      expect(messaging.replies, isEmpty);
      client.pendingConnect!.complete();
      await settleLiveStreams(tester);
    });

    testWidgets('should clear posted replies when a desktop read arrives', (
      tester,
    ) async {
      await launch(tester);
      messaging.replies.addAll({'trip': 42, 'home': 3});
      client.emitEvent(
        const ChatConversationReadEvent(conversationId: 'trip', throughId: 42),
      );
      await settleLiveStreams(tester);
      expect(messaging.replies, {'home': 3});
    });

    testWidgets(
      'should reconcile a missed read on sync and a late alert on resume',
      (tester) async {
        await launch(tester);
        messaging.replies['trip'] = 42;
        client.syncedConversations = [summary(42)];
        await tester.runAsync(stack.service.syncConversations);
        await settleLiveStreams(tester);
        expect(messaging.replies, isEmpty);
        push.setForeground(active: false);
        messaging.replies['trip'] = 42;
        push.setForeground(active: true);
        await settleLiveStreams(tester);
        expect(messaging.replies, isEmpty);
      },
    );

    testWidgets('should ignore unrelated and stale foreground read pushes', (
      tester,
    ) async {
      await launch(tester);
      messaging.replies['trip'] = 43;
      messaging.readUpdates
        ..add((pairing: _otherPairing, conversationId: 'trip', throughId: 43))
        ..add((pairing: _pairing, conversationId: 'trip', throughId: 42));
      await tester.pump();
      expect(messaging.replies, {'trip': 43});
      messaging.readUpdates.add((
        pairing: _pairing,
        conversationId: 'trip',
        throughId: 43,
      ));
      await tester.pump();
      expect(messaging.replies, isEmpty);
    });

    testWidgets('should never restore consent from a late permission dialog', (
      tester,
    ) async {
      push = await createService(tester);
      final permission = Completer<bool>();
      messaging.permission = permission.future;
      final allowing = push.allow(gateway);
      await push.forget(gateway);
      permission.complete(true);
      expect(await allowing, isFalse);
      expect((await consent.load()).pairing, isNull);
    });

    testWidgets(
      'should ignore the previous installation retiring during rotation',
      (tester) async {
        await launch(tester);
        messaging.fid = _next;
        messaging.retirements.add(_fid);
        messaging.registrations.add(_next);
        await tester.pump();
        expect(messaging.changes, ['register $_fid', 'register $_next']);
        expect(client.pushClears, 0);
        expect(client.pushRequests.last.fid, _next);
      },
    );

    testWidgets('should drop consent if the plugin revokes this device', (
      tester,
    ) async {
      client.pushError = const ChatUnauthorizedException('revoked');
      await launch(tester);
      messaging.requests.add(_challenge);
      await tester.pump();
      expect((await consent.load()).pairing, isNull);
      expect(messaging.changes, ['register $_fid', 'delete $_fid']);
      expect(client.pushConfirmations, isEmpty);
    });

    testWidgets('should clear a grant even when Firebase cleanup is offline', (
      tester,
    ) async {
      messaging
        ..offline = true
        ..enabled = false;
      await launch(tester);
      expect((await consent.load()).cleanupPending, isTrue);
      expect(client.pushClears, 1);
      expect(client.pushRequests, isEmpty);
    });

    testWidgets('should skip without asking the OS for permission', (
      tester,
    ) async {
      await choose(tester, 'Not now');
      expect(find.text('Ask anything'), findsOneWidget);
      expect(messaging.prompts, 0);
      expect((await consent.load()).pairing, isNull);
      expect(client.pushRequests, isEmpty);
      expect(messaging.changes, isEmpty);
    });
    testWidgets('should enter chat without push after denial', (tester) async {
      messaging.enabled = false;
      await choose(tester, 'Allow notifications');
      expect(find.text('Ask anything'), findsOneWidget);
      expect(messaging.prompts, 1);
      expect((await consent.load()).pairing, isNull);
      expect(client.pushRequests, isEmpty);
      expect(messaging.changes, isEmpty);
    });
    testWidgets('should enable push for this device on consent', (
      tester,
    ) async {
      await choose(tester, 'Allow notifications');
      expect((await consent.load()).enabledPairing, _pairing);
      expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
      expect(client.pushConfirmations, isEmpty);
      expect(find.text('Ask anything'), findsOneWidget);
    });
    testWidgets(
      'should confirm only once when a challenge beats the begin response',
      (tester) async {
        final response = Completer<bool>();
        client.pendingBegin = response.future;
        await launch(tester);
        messaging.requests
          ..add(_challenge)
          ..add(_challenge);
        await tester.pump();
        expect(client.pushConfirmations, isEmpty);
        response.complete(false);
        await tester.pump();
        messaging.requests.add(_challenge);
        await tester.pump();
        expect(client.pushConfirmations, [
          (fid: _fid, requestId: _id, challenge: _answer),
        ]);
      },
    );
    testWidgets(
      'should ignore a challenge for another binding, request or invalid nonce',
      (tester) async {
        await launch(tester);
        messaging.requests
          ..add((requestId: _id, challenge: _answer, binding: _otherPairing))
          ..add((requestId: _answer, challenge: _answer, binding: _binding))
          ..add((requestId: _id, challenge: '$_answer=', binding: _binding))
          ..add((requestId: _id, challenge: 'B' * 43, binding: _binding));
        await tester.pump();
        expect(client.pushConfirmations, isEmpty);
      },
    );
    testWidgets(
      'should ignore an unsolicited challenge for an existing grant',
      (tester) async {
        client.pushAuthorized = true;
        await launch(tester);
        messaging.requests.add(_challenge);
        await tester.pump();
        expect(client.pushConfirmations, isEmpty);
      },
    );
    testWidgets('should expire after sixty seconds and retry after cooldown', (
      tester,
    ) async {
      await launch(tester);
      await tester.pump(const Duration(seconds: 60));
      messaging.requests.add(_challenge);
      await push.refresh();
      await tester.pump();
      expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
      await tester.pump(const Duration(minutes: 20));
      expect(client.pushRequests, [
        (fid: _fid, requestId: _id),
        (fid: _fid, requestId: _answer),
      ]);
      messaging.requests.add(_challenge);
      await tester.pump();
      expect(client.pushConfirmations, isEmpty);
    });
    testWidgets('should retry unavailable pushes without disrupting chat', (
      tester,
    ) async {
      client.pushError = const ChatGatewayUnavailableException('offline');
      await launch(tester);
      await push.refresh();
      expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
      expect(find.text('Ask anything'), findsOneWidget);
      client.pushError = null;
      await tester.pump(const Duration(minutes: 20));
      expect(client.pushRequests.last, (fid: _fid, requestId: _answer));
    });
    testWidgets('should reject an old challenge on foreground return', (
      tester,
    ) async {
      await launch(tester);
      push.setForeground(active: false);
      messaging.requests.add(_challenge);
      await tester.pump();
      push.setForeground(active: true);
      await tester.pump();
      messaging.requests.add(_challenge);
      await tester.pump();
      expect(client.pushConfirmations, isEmpty);
      expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
    });
    testWidgets('should reject a challenge after a disconnect and reconnect', (
      tester,
    ) async {
      await launch(tester);
      client
        ..emitConnectionState(ChatGatewayConnectionState.connecting)
        ..emitConnectionState(ChatGatewayConnectionState.connected);
      await tester.pump();
      messaging.requests.add(_challenge);
      await tester.pump();
      expect(client.pushConfirmations, isEmpty);
    });
    testWidgets(
      'should reauthorize a rotated installation and discard late SDK events',
      (tester) async {
        await launch(tester);
        messaging.fid = _next;
        messaging.registrations.add(_next);
        await tester.pump();
        messaging.registrations.add(_fid);
        messaging.retirements.add(_fid);
        messaging.requests.add(_challenge);
        await tester.pump();
        expect(client.pushRequests, [
          (fid: _fid, requestId: _id),
          (fid: _next, requestId: _answer),
        ]);
        expect(client.pushConfirmations, isEmpty);
        expect(client.pushClears, 0);
      },
    );
    testWidgets(
      'should check the installation even without a rotation callback',
      (tester) async {
        await launch(tester);
        messaging.fid = _next;
        messaging.requests.add(_challenge);
        await tester.pump();
        expect(client.pushConfirmations, isEmpty);
        expect(client.pushRequests.last.fid, _next);
      },
    );
    testWidgets(
      'should check the stored grant again on reconnect after relay key loss',
      (tester) async {
        client.pushAuthorized = true;
        await launch(tester);
        client
          ..pushAuthorized = false
          ..emitConnectionState(ChatGatewayConnectionState.connecting)
          ..emitConnectionState(ChatGatewayConnectionState.connected);
        await settleLiveStreams(tester);
        expect(client.pushRequests, [
          (fid: _fid, requestId: _id),
          (fid: _fid, requestId: _answer),
        ]);
        expect(messaging.prompts, 0);
      },
    );
    testWidgets(
      'should retire push when OS permission is withdrawn during a challenge',
      (tester) async {
        await launch(tester);
        messaging.enabled = false;
        messaging.requests.add(_challenge);
        await tester.pump();
        expect(client.pushConfirmations, isEmpty);
        expect(client.pushClears, 1);
        expect((await consent.load()).enabledPairing, isNull);
        expect(messaging.changes, ['register $_fid', 'delete $_fid']);
        expect(messaging.clears, 1);
      },
    );
    testWidgets(
      'should resume with a fresh identity after restoring permission',
      (tester) async {
        messaging.enabled = false;
        await launch(tester);
        messaging.enabled = true;
        await push.refresh();
        await tester.pump();
        expect(client.pushRequests, [(fid: _next, requestId: _id)]);
      },
    );
    testWidgets(
      'should clear consent that belongs to another pairing on launch',
      (tester) async {
        await launch(tester, pairingId: _otherPairing);
        expect(client.pushRequests, isEmpty);
        expect(messaging.changes, ['delete $_fid']);
        expect((await consent.load()).pairing, isNull);
      },
    );
    testWidgets('should ignore stale launch and warm taps after re-pairing', (
      tester,
    ) async {
      messaging.initial = Future.syncValue((
        pairing: _otherPairing,
        destination: 'trip',
      ));
      await launch(tester);
      messaging.taps.add((pairing: _otherPairing, destination: 'inbox'));
      await settleLiveStreams(tester);
      expect(stack.controller.activeConversationId, isNot('trip'));
      expect(stack.controller.showingInbox, isFalse);
    });
    testWidgets('should open the requested thread at launch', (tester) async {
      messaging.initial = Future.syncValue((
        pairing: _pairing,
        destination: 'trip',
      ));
      await launch(tester);
      expect(stack.controller.activeConversationId, 'trip');
    });
    testWidgets('should open the requested thread once notifications are '
        'ready after the first frame', (tester) async {
      messaging.initial = Future.syncValue((
        pairing: _pairing,
        destination: 'trip',
      ));
      final ready = Completer<PushService?>();
      await launch(tester, ready: ready);
      expect(find.text('Ask anything'), findsOneWidget);
      expect(client.pushRequests, isEmpty);

      ready.complete(push);
      await settleLiveStreams(tester);

      expect(stack.controller.activeConversationId, 'trip');
      expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
      expect(client.connectedTargets, hasLength(1));
    });
    testWidgets('should keep the chat opened before notifications are ready', (
      tester,
    ) async {
      final ready = Completer<PushService?>();
      await launch(tester, ready: ready);
      stack.controller.openConversation('trip');
      await settleLiveStreams(tester);

      ready.complete(push);
      await settleLiveStreams(tester);

      expect(stack.controller.activeConversationId, 'trip');
      messaging.taps.add(_inbox);
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
    });
    testWidgets('should take back alerts that the sync settled before '
        'notifications were ready', (tester) async {
      client
        ..syncedConversations = [summary(43)]
        ..syncedPrompts = [prompt('home', ChatPromptKind.approval)];
      messaging.waiting.addAll({'trip', 'home'});
      messaging.replies.addAll({'trip': 43, 'home': 3});
      final ready = Completer<PushService?>();
      await launch(tester, ready: ready);
      expect(messaging.waiting, {'trip', 'home'});

      ready.complete(push);
      await settleLiveStreams(tester);

      expect(messaging.waiting, {'home'});
      expect(messaging.replies, {'home': 3});
    });
    testWidgets('should not register while Apollo is in the background when '
        'notifications become ready', (tester) async {
      final ready = Completer<PushService?>();
      await launch(tester, ready: ready);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      ready.complete(push);
      await settleLiveStreams(tester);
      expect(client.pushRequests, isEmpty);

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settleLiveStreams(tester);
      expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
    });
    testWidgets('should drop consent for a phone that Hermes refused before '
        'notifications were ready', (tester) async {
      client.connectError = const ChatUnauthorizedException('revoked');
      final ready = Completer<PushService?>();
      await launch(tester, ready: ready);
      await tester.tap(find.text('Pair again'));
      await tester.pump(const Duration(seconds: 1));

      ready.complete(push);
      await settleLiveStreams(tester, settleAnimations: false);

      expect((await consent.load()).pairing, isNull);
      expect(revoked, gateway.deviceId);
      expect(messaging.clears, 1);
      expect(client.pushRequests, isEmpty);
    });
    testWidgets('should let go of notifications that become ready after the '
        'app is gone', (tester) async {
      final ready = Completer<PushService?>();
      await launch(tester, ready: ready);
      await tester.pumpWidget(const Placeholder());
      ready.complete(push);
      await settleLiveStreams(tester);
      expect(messaging.taps.hasListener, isFalse);
      expect(client.pushRequests, isEmpty);
    });
    testWidgets('should follow only the new notifications once they replace '
        'the old ones', (tester) async {
      await launch(tester);
      final (oldPush, oldMessaging) = (push, messaging);
      addTearDown(oldMessaging.dispose);
      addTearDown(oldPush.dispose);
      messaging = _Messaging();
      push = await createService(tester);
      await push.restore(gateway);

      await tester.pumpWidget(buildApp(Future.syncValue(push)));
      await settleLiveStreams(tester);

      oldMessaging.taps.add(_inbox);
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isFalse);
      messaging.taps.add(_inbox);
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
    });
    testWidgets('should ask for permission after pairing only once '
        'notifications are ready', (tester) async {
      final ready = Completer<PushService?>();
      await launch(tester, paired: false, ready: ready);
      expect(find.text('Allow notifications'), findsNothing);
      ready.complete(push);
      await tester.pumpAndSettle();
      expect(find.text('Allow notifications'), findsOneWidget);
    });
    testWidgets('should open the chat after pairing without asking when '
        'Firebase is unavailable', (tester) async {
      final ready = Completer<PushService?>();
      await launch(tester, paired: false, ready: ready);
      ready.complete(null);
      await settleLiveStreams(tester);
      expect(find.text('Ask anything'), findsOneWidget);
      expect(messaging.prompts, 0);
    });
    testWidgets('should open Inbox over another route', (tester) async {
      await launch(tester);
      await tester.tap(find.byTooltip('Conversations'));
      await tester.pumpAndSettle();
      messaging.taps.add(_inbox);
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
      await tester.binding.handlePopRoute();
      await settleLiveStreams(tester);
      expect(find.text('Ask anything'), findsOneWidget);
      expect(find.byTooltip('Conversations'), findsOneWidget);
    });
    testWidgets('should prefer a newer tap over a delayed launch', (
      tester,
    ) async {
      final initial = Completer<PushTap?>();
      messaging.initial = initial.future;
      await launch(tester);
      messaging.taps.add(_inbox);
      await settleLiveStreams(tester);
      initial.complete((pairing: _pairing, destination: 'stale'));
      await settleLiveStreams(tester);
      expect(stack.controller.showingInbox, isTrue);
    });
    testWidgets('should ignore old callbacks after offline unpair', (
      tester,
    ) async {
      await launch(tester);
      stack.controller.openInbox();
      client.emitConnectionState(ChatGatewayConnectionState.disconnected);
      await push.forget(gateway);
      expect(revoked, gateway.deviceId);
      messaging.registrations.add(_fid);
      messaging.requests.add(_challenge);
      messaging.taps.add((pairing: _pairing, destination: 'stale'));
      await settleLiveStreams(tester);
      expect(client.pushConfirmations, isEmpty);
      expect(stack.controller.showingInbox, isTrue);
      expect((await consent.load()).pairing, isNull);
    });

    testWidgets(
      'should persist offline cleanup and block the retired installation',
      (tester) async {
        await launch(tester);
        messaging.offline = true;
        await push.forget(gateway);
        await tester.pump();
        final pending = await consent.load();
        expect(
          (pending.cleanupPending, pending.retired, pending.enabledPairing),
          (true, _fingerprint, null),
        );
        push.dispose();
        push = await createService(tester);
        await push.restore(null);
        await push.allow(gateway);
        push.attach(gateway, stack.controller.openConversation);
        await tester.pump();
        expect(messaging.changes, ['register $_fid']);
        messaging
          ..offline = false
          ..reuse = true;
        await push.refresh();
        await tester.pump();
        expect(client.pushRequests, [(fid: _fid, requestId: _id)]);
        expect((await consent.load()).enabledPairing, isNull);
        messaging.reuse = false;
        await push.refresh();
        await tester.pump();
        expect(client.pushRequests.last.fid, _next);
        expect((await consent.load()).enabledPairing, _pairing);
        push.dispose();
      },
    );

    testWidgets('should serialize registration, retirement and re-pairing', (
      tester,
    ) async {
      final registering = Completer<void>();
      final deleting = Completer<void>();
      messaging
        ..registering = registering.future
        ..deleting = deleting.future;
      await launch(tester);
      await push.forget(gateway);
      final next = buildTestPairedGateway(deviceId: 'next-phone');
      await push.allow(next);
      await client.connect(
        ChatGatewayTarget(
          relayUri: next.relayUri,
          mailboxId: next.mailboxId,
          deviceId: next.deviceId,
          deviceSecret: next.deviceSecret,
          pluginPublicKey: next.pluginPublicKey,
        ),
      );
      push.attach(next, stack.controller.openConversation);
      await tester.pump();
      expect(messaging.changes, ['register $_fid']);
      registering.complete();
      await tester.pump();
      expect(client.pushRequests, isEmpty);
      deleting.complete();
      await tester.pump();
      expect(messaging.changes, [
        'register $_fid',
        'delete $_fid',
        'register $_next',
      ]);
      expect(client.pushRequests, [(fid: _next, requestId: _id)]);
      expect((await consent.load()).enabledPairing, _otherPairing);
    });
  });
}

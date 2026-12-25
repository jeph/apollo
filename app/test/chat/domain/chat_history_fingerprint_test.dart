import 'package:apollo/chat/domain/chat_attachment.dart';
import 'package:apollo/chat/domain/chat_history_fingerprint.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:flutter_test/flutter_test.dart';

ChatMessage _message({
  required int localId,
  required int? serverMessageId,
  required ChatMessageRole role,
  required String content,
  DateTime? createdAt,
  String? clientMessageId,
  List<ActivityStep> steps = const [],
}) {
  return ChatMessage(
    localId: localId,
    conversationId: 'conv-fp',
    serverMessageId: serverMessageId,
    clientMessageId: clientMessageId,
    role: role,
    content: content,
    createdAt: createdAt ?? DateTime.utc(2026, 12, 10, 12, 0, localId),
    steps: steps,
  );
}

void main() {
  final sha256 = CryptographySha256Digest();

  group('computeHistoryPageFingerprint', () {
    test(
      'should include opaque attachment metadata in v2 fingerprints',
      () async {
        const photo = ChatAttachment(
          id: '0123456789abcdef0123456789abcdef',
          name: 'café.png',
          mimeType: 'image/png',
          sizeBytes: 3,
        );
        final hash = await computeHistoryPageFingerprint([
          ChatMessage(
            localId: 1,
            serverMessageId: 7,
            conversationId: 'thread',
            role: ChatMessageRole.user,
            content: '',
            createdAt: DateTime.utc(2026),
            attachments: const [photo],
          ),
        ], sha256: sha256);
        expect(
          hash,
          'v2:edc1cfb4ad7cdc29c09c95605218c323b8d7d75829680f987e3a043844874b03',
        );
      },
    );
    test('should match the plugin for spoken lines', () async {
      final hash = await computeHistoryPageFingerprint([
        ChatMessage(
          localId: 1,
          serverMessageId: 1,
          conversationId: 'thread',
          role: ChatMessageRole.user,
          content: 'Find a train',
          createdAt: DateTime.utc(2026),
          spokenLines: const [
            (isUser: true, isRequest: false, text: 'Olá!'),
            (isUser: false, isRequest: false, text: 'Hey 🚆'),
            (isUser: true, isRequest: true, text: 'Find a train'),
          ],
        ),
      ], sha256: sha256);

      expect(
        hash,
        'v2:d92338e93062b069f5c04fcd068e7f2a5cc9b13d5927b0120d25c8fe9a1fccf9',
      );
    });

    test('should match plugin v2 golden vectors for empty, Unicode multiline, '
        'delimiter-boundary, and activity-step messages', () async {
      final emptyFp = await computeHistoryPageFingerprint(
        const [],
        sha256: sha256,
      );
      expect(
        emptyFp,
        equals(
          'v2:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
        ),
      );

      final unicodeFp = await computeHistoryPageFingerprint([
        _message(
          localId: 10,
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'Hello 🇵🇹',
          clientMessageId: 'c1',
        ),
        _message(
          localId: 20,
          serverMessageId: 2,
          role: ChatMessageRole.assistant,
          content: 'Olá!\nLine 2\n🎉 café',
        ),
      ], sha256: sha256);
      expect(
        unicodeFp,
        equals(
          'v2:8a8733207b8f5802ba4ea2e1c505cee214613a1ac9e8a7f89cd820f2f7796cd7',
        ),
      );

      final oneMessageFp = await computeHistoryPageFingerprint([
        _message(
          localId: 1,
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'a\n2:assistant:1:b',
        ),
      ], sha256: sha256);
      final twoMessagesFp = await computeHistoryPageFingerprint([
        _message(
          localId: 1,
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'a',
        ),
        _message(
          localId: 2,
          serverMessageId: 2,
          role: ChatMessageRole.assistant,
          content: 'b',
        ),
      ], sha256: sha256);

      expect(
        oneMessageFp,
        equals(
          'v2:18e34c63b65cf39a2de65f7db3da22a7f7dfbc5475dba988219a1cd6e33a97c7',
        ),
      );
      expect(
        twoMessagesFp,
        equals(
          'v2:177b0dac7f080a4df99c44c2c3828d3d7163b62466f6fe915a9827774d9f4787',
        ),
      );
      expect(oneMessageFp, isNot(equals(twoMessagesFp)));

      final withStepsFp = await computeHistoryPageFingerprint([
        _message(
          localId: 1,
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'Find pasta',
        ),
        _message(
          localId: 2,
          serverMessageId: 2,
          role: ChatMessageRole.assistant,
          content: 'Three places nearby.',
          steps: [
            ActivityStep(
              stepId: 'thought-1',
              kind: ActivityStepKind.thought,
              status: ActivityStepStatus.completed,
              timestamp: DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
              durationMs: 3000,
              text: 'Four people, Saturday 7:30 🍝',
            ),
            ActivityStep(
              stepId: 'tool-1',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.completed,
              timestamp: DateTime.fromMillisecondsSinceEpoch(3500, isUtc: true),
              durationMs: 1800,
              toolName: 'web_search',
              arguments: '{"query":"pasta near home"}',
              result: '{"results":[{"title":"Osteria Lume"}]}',
            ),
            ActivityStep(
              stepId: 'tool-2',
              kind: ActivityStepKind.tool,
              status: ActivityStepStatus.failed,
              timestamp: DateTime.fromMillisecondsSinceEpoch(4200, isUtc: true),
              toolName: 'calendar_check',
              arguments: '{"date":"2026-12-12"}',
              error: 'Calendar API timed out',
            ),
          ],
        ),
      ], sha256: sha256);

      expect(
        withStepsFp,
        equals(
          'v2:e1e07c9d6de901656502dd467c8ba8bbfb135a6de509f140e740420781bcb974',
        ),
      );

      final differentStepFp = await computeHistoryPageFingerprint([
        _message(
          localId: 1,
          serverMessageId: 1,
          role: ChatMessageRole.user,
          content: 'Find pasta',
        ),
        _message(
          localId: 2,
          serverMessageId: 2,
          role: ChatMessageRole.assistant,
          content: 'Three places nearby.',
          steps: [
            ActivityStep(
              stepId: 'thought-1',
              kind: ActivityStepKind.thought,
              status: ActivityStepStatus.completed,
              timestamp: DateTime.fromMillisecondsSinceEpoch(2000, isUtc: true),
              durationMs: 3100,
              text: 'Four people, Saturday 7:30 🍝',
            ),
          ],
        ),
      ], sha256: sha256);
      expect(differentStepFp, isNot(equals(withStepsFp)));
    });

    test('should ignore local metadata and unsynced rows while changing on '
        'server ID, role, content, or order mutations', () async {
      final base = [
        _message(
          localId: 1,
          serverMessageId: 10,
          role: ChatMessageRole.user,
          content: 'alpha',
          clientMessageId: 'client-1',
          createdAt: DateTime.utc(2026, 12, 10, 12),
        ),
        _message(
          localId: 2,
          serverMessageId: 11,
          role: ChatMessageRole.assistant,
          content: 'beta',
          createdAt: DateTime.utc(2026, 12, 10, 12, 1),
        ),
      ];
      final metadataVariant = [
        _message(
          localId: 99,
          serverMessageId: 10,
          role: ChatMessageRole.user,
          content: 'alpha',
          createdAt: DateTime.utc(2026, 12, 11),
        ),
        _message(
          localId: 100,
          serverMessageId: null,
          role: ChatMessageRole.user,
          content: 'unsynced local row',
        ),
        _message(
          localId: 101,
          serverMessageId: 11,
          role: ChatMessageRole.assistant,
          content: 'beta',
          clientMessageId: 'client-2',
          createdAt: DateTime.utc(2026, 12, 11, 1),
        ),
      ];

      final baseFp = await computeHistoryPageFingerprint(base, sha256: sha256);
      expect(
        await computeHistoryPageFingerprint(metadataVariant, sha256: sha256),
        equals(baseFp),
      );

      final editedContentFp = await computeHistoryPageFingerprint([
        _message(
          localId: 1,
          serverMessageId: 10,
          role: ChatMessageRole.user,
          content: 'alpha!',
        ),
        base[1],
      ], sha256: sha256);
      final changedIdFp = await computeHistoryPageFingerprint([
        base[0],
        _message(
          localId: 2,
          serverMessageId: 12,
          role: ChatMessageRole.assistant,
          content: 'beta',
        ),
      ], sha256: sha256);
      final changedRoleFp = await computeHistoryPageFingerprint([
        _message(
          localId: 1,
          serverMessageId: 10,
          role: ChatMessageRole.assistant,
          content: 'alpha',
        ),
        base[1],
      ], sha256: sha256);
      final swappedOrderFp = await computeHistoryPageFingerprint([
        base[1],
        base[0],
      ], sha256: sha256);

      expect(editedContentFp, isNot(equals(baseFp)));
      expect(changedIdFp, isNot(equals(baseFp)));
      expect(changedRoleFp, isNot(equals(baseFp)));
      expect(swappedOrderFp, isNot(equals(baseFp)));
    });
  });
}

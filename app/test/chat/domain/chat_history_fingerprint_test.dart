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
}) {
  return ChatMessage(
    localId: localId,
    conversationId: 'conv-fp',
    serverMessageId: serverMessageId,
    clientMessageId: clientMessageId,
    role: role,
    content: content,
    createdAt: createdAt ?? DateTime.utc(2026, 12, 10, 12, 0, localId),
  );
}

void main() {
  final sha256 = CryptographySha256Digest();

  group('computeHistoryPageFingerprint', () {
    test('should match plugin golden vectors for empty, Unicode multiline, '
        'and delimiter-boundary messages', () async {
      final emptyFp = await computeHistoryPageFingerprint(
        const [],
        sha256: sha256,
      );
      expect(
        emptyFp,
        equals(
          'v1:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855',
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
          'v1:1edc2e11158ffdee5a190a8964ff87e10eb1c97cc9af0f78700f22f6f2b75ff1',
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
          'v1:ae3b6f35e119331ad5571a602b9e0fb71fd1838258cf453f192091cc248d6d5c',
        ),
      );
      expect(
        twoMessagesFp,
        equals(
          'v1:b51d88d3d158836a282bd32f1feba2ad0663ad06619e0efae4f0c279ea49cd34',
        ),
      );
      expect(oneMessageFp, isNot(equals(twoMessagesFp)));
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

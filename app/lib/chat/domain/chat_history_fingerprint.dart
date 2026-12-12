import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_constants.dart';
import 'package:apollo/chat/domain/chat_models.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:apollo/shared/hex.dart';

Future<String> computeHistoryPageFingerprint(
  List<ChatMessage> messages, {
  required Sha256Digest sha256,
}) async {
  final builder = BytesBuilder(copy: false);
  for (final message in messages) {
    final serverId = message.serverMessageId;
    if (serverId == null) {
      continue;
    }
    final contentBytes = utf8.encode(message.content);
    final roleWire = switch (message.role) {
      ChatMessageRole.user => 'user',
      ChatMessageRole.assistant => 'assistant',
    };
    builder
      ..add(ascii.encode('$serverId:$roleWire:${contentBytes.length}:'))
      ..add(contentBytes)
      ..addByte(0x0a);
  }
  final digest = await sha256.hash(builder.takeBytes());
  return '$historyFingerprintVersion:${encodeLowerHex(digest)}';
}

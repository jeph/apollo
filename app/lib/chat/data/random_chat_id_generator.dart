import 'dart:math';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_ports.dart';

final class RandomChatIdGenerator implements ChatIdGenerator {
  new({Random? random}) : _random = random ?? Random.secure();

  final Random _random;

  @override
  String nextConversationId() => _nextUuidV4();

  @override
  String nextClientMessageId() => _nextUuidV4();

  String _nextUuidV4() {
    final bytes = Uint8List(16);
    for (var i = 0; i < bytes.length; i++) {
      bytes[i] = _random.nextInt(256);
    }
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    final hex = bytes
        .map((byte) => byte.toRadixString(16).padLeft(2, '0'))
        .join();
    return '${hex.substring(0, 8)}-'
        '${hex.substring(8, 12)}-'
        '${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-'
        '${hex.substring(20, 32)}';
  }
}

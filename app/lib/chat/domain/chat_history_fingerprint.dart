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
    final steps = message.steps!;
    final contentBytes = utf8.encode(message.content);
    final roleWire = switch (message.role) {
      ChatMessageRole.user => 'user',
      ChatMessageRole.assistant => 'assistant',
    };
    builder
      ..add(ascii.encode('$serverId:$roleWire:${contentBytes.length}:'))
      ..add(contentBytes)
      ..add(ascii.encode(':${steps.length}\n'));
    for (var i = 0; i + 1 < message.steeringParts.length; i++) {
      final lines = '\n'.allMatches(message.steeringParts[i]).length + 1;
      builder.add(ascii.encode('steer:$lines\n'));
    }
    for (final line in message.spokenLines) {
      final speaker = line.isUser ? 'user' : 'voice';
      builder.add(ascii.encode('spoken:$speaker:${line.isRequest ? 1 : 0}:'));
      _appendLengthPrefixed(builder, line.text);
      builder.addByte(0x0a);
    }
    for (final step in steps) {
      _appendStepFingerprint(builder, step);
    }
    for (final attachment in message.attachments) {
      builder.add(
        ascii.encode(attachment.inlineImage ? 'inline_image:' : 'attachment:'),
      );
      _appendLengthPrefixed(builder, attachment.id);
      _appendLengthPrefixed(builder, attachment.name);
      _appendLengthPrefixed(builder, attachment.mimeType);
      builder.add(ascii.encode(':${attachment.sizeBytes}\n'));
    }
  }
  final digest = await sha256.hash(builder.takeBytes());
  return '$historyFingerprintVersion:${encodeLowerHex(digest)}';
}

void _appendStepFingerprint(BytesBuilder builder, ActivityStep step) {
  final kindWire = switch (step.kind) {
    ActivityStepKind.thought => 'thought',
    ActivityStepKind.tool => 'tool',
  };
  final statusWire = switch (step.status) {
    ActivityStepStatus.running => 'running',
    ActivityStepStatus.completed => 'completed',
    ActivityStepStatus.failed => 'failed',
  };
  final durationPart = step.durationMs == null ? '-' : '${step.durationMs}';

  builder.add(ascii.encode('step:'));
  _appendLengthPrefixed(builder, step.stepId);
  builder.add(ascii.encode(':$kindWire:$statusWire:$durationPart:'));
  for (final fieldValue in <String?>[
    step.text,
    step.toolName,
    step.arguments,
    step.result,
    step.error,
  ]) {
    _appendOptionalLengthPrefixed(builder, fieldValue);
    builder.addByte(0x3a);
  }
  builder.addByte(0x0a);
}

void _appendLengthPrefixed(BytesBuilder builder, String value) {
  final encoded = utf8.encode(value);
  builder
    ..add(ascii.encode('${encoded.length}:'))
    ..add(encoded);
}

void _appendOptionalLengthPrefixed(BytesBuilder builder, String? value) {
  if (value == null) {
    builder.addByte(0x2d);
    return;
  }
  _appendLengthPrefixed(builder, value);
}

import 'dart:convert';
import 'dart:typed_data';

import 'package:apollo/chat/domain/chat_validation.dart';
import 'package:apollo/notifications/data/push_destination.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/sha256_digest.dart';
import 'package:cryptography/cryptography.dart';

typedef _Preview = ({String title, String body, NoticeApproval? approval});

final class PushPreviewDecoder {
  new({required this._sha256});

  static const _maxEnvelopeBytes = 2250;
  static const _fallbackBodies = {
    'reply': 'New reply',
    'waiting': 'Waiting for your answer',
    'inbox': 'New in your Inbox',
    'failure': 'Something went wrong',
    'question_timeout': 'The question timed out',
    'approval_timeout': 'The approval timed out',
  };

  final Sha256Digest _sha256;
  final _cipher = Chacha20.poly1305Aead();

  Future<SystemNotice?> decode(
    Map<String, Object?> data, {
    required Uint8List? key,
  }) async {
    final destination = pushDestination(data);
    final tag = data['tag'];
    if (destination == null || tag is! String) return null;

    final kind = data['kind']! as String;
    final identity = await noticeIdentity(_sha256, destination);
    if (tag != identity.tag) return null;
    final preview = switch (kind) {
      'question_timeout' || 'approval_timeout' => null,
      _ => await _open(data['preview'], key, destination, kind),
    };
    return SystemNotice(
      destination: destination,
      tag: tag,
      id: identity.id,
      title: preview?.title ?? 'Hermes',
      body: preview?.body ?? _fallbackBodies[kind]!,
      waiting: kind == 'waiting',
      messageId: switch (kind) {
        'reply' || 'inbox' => pushMessageId(data['message_id']),
        _ => null,
      },
      approval: kind == 'waiting' ? preview?.approval : null,
    );
  }

  Future<_Preview?> _open(
    Object? preview,
    Uint8List? key,
    String destination,
    String kind,
  ) async {
    if (key == null ||
        key.length != _cipher.secretKeyLength ||
        preview is! String ||
        preview.length > _maxEnvelopeBytes * 4 ~/ 3) {
      return null;
    }

    try {
      final envelope = decodeBase64Url(preview);
      final nonceLength = _cipher.nonceLength;
      final macLength = _cipher.macAlgorithm.macLength;
      if (envelope.length <= nonceLength + macLength ||
          encodeBase64UrlNoPad(envelope) != preview) {
        return null;
      }
      final box = SecretBox.fromConcatenation(
        envelope,
        nonceLength: nonceLength,
        macLength: macLength,
        copy: false,
      );
      final plaintext = await _cipher.decrypt(
        box,
        secretKey: SecretKey(key),
        aad: utf8.encode('apollo.push.v1:$destination:$kind'),
      );
      final json = jsonDecode(utf8.decode(plaintext));
      return switch (json) {
        {'title': final String title, 'body': final String body} => (
          title: title,
          body: body,
          approval: _approval(json['approval']),
        ),
        _ => null,
      };
    } on SecretBoxAuthenticationError {
      return null;
    } on FormatException {
      return null;
    }
  }
}

NoticeApproval? _approval(Object? json) => switch (json) {
  {
    'prompt_id': final String promptId,
    'approve_label': final String approveLabel,
    'deny_label': final String denyLabel,
  }
      when isValidPromptId(promptId) =>
    (promptId: promptId, approveLabel: approveLabel, denyLabel: denyLabel),
  _ => null,
};

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:apollo/notifications/data/push_preview_decoder.dart';
import 'package:apollo/notifications/domain/system_notice.dart';
import 'package:apollo/shared/base64url.dart';
import 'package:apollo/shared/crypto/cryptography_sha256_digest.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../noise/hex_codec.dart';

void main() {
  group('PushPreviewDecoder', () {
    final sha256 = CryptographySha256Digest();
    final decoder = PushPreviewDecoder(sha256: sha256);
    final file = File('../schema/push_preview.json');
    final vector = jsonDecode(file.readAsStringSync()) as Map<String, Object?>;
    final key = hexToBytes(vector['key_hex']! as String);
    final destination = vector['conversation_id']! as String;
    final vectorKind = vector['kind']! as String;
    final preview = vector['preview']! as String;
    const abcTag = 'ungWv48Bz-pBQUDeXa4iI7ADYaOWF3qctBD_YfIAFa0';
    late final String tag;
    late final Map<String, Object?> push;
    late final Matcher fallback;

    setUpAll(() async {
      tag = encodeBase64UrlNoPad(await sha256.hash(utf8.encode(destination)));
      push = {
        'conversation_id': destination,
        'kind': vectorKind,
        'tag': tag,
        'preview': preview,
      };
      fallback = _notice(destination, tag, body: 'New reply');
    });

    Future<String> seal(List<int> plaintext, {String kind = 'reply'}) async {
      final box = await Chacha20.poly1305Aead().encrypt(
        plaintext,
        secretKey: SecretKey(key),
        aad: utf8.encode('apollo.push.v1:$destination:$kind'),
      );
      return encodeBase64UrlNoPad(box.concatenation());
    }

    test('should open the shared plugin preview including Unicode', () async {
      final expected = _notice(
        destination,
        tag,
        title: vector['title']! as String,
        body: vector['body']! as String,
      );

      expect(await decoder.decode(push, key: key), expected);
    });

    test('should read the approval buttons from the plugin preview', () async {
      final shared = File('../schema/push_approval_preview.json');
      final vector =
          jsonDecode(shared.readAsStringSync()) as Map<String, Object?>;
      final approval = vector['approval']! as Map<String, Object?>;

      final notice = await decoder.decode({
        'conversation_id': vector['conversation_id'],
        'kind': vector['kind'],
        'tag': tag,
        'preview': vector['preview'],
      }, key: hexToBytes(vector['key_hex']! as String));

      expect(
        notice,
        _notice(
          destination,
          tag,
          title: vector['title']! as String,
          body: vector['body']! as String,
          waiting: true,
        ),
      );
      expect(notice!.approval, (
        promptId: approval['prompt_id'],
        approveLabel: approval['approve_label'],
        denyLabel: approval['deny_label'],
      ));
    });

    test('should show an alert without buttons for a bad approval', () async {
      for (final (kind, approval) in [
        ('waiting', '{"prompt_id":"approval:1","approve_label":"Yes"}'),
        (
          'waiting',
          '{"prompt_id":"not valid","approve_label":"Yes","deny_label":"No"}',
        ),
        ('waiting', '"approval:1"'),
        (
          'reply',
          '{"prompt_id":"approval:1","approve_label":"Yes","deny_label":"No"}',
        ),
      ]) {
        final sealed = await seal(
          utf8.encode('{"title":"a","body":"b","approval":$approval}'),
          kind: kind,
        );
        final notice = await decoder.decode({
          ...push,
          'kind': kind,
          'preview': sealed,
        }, key: key);

        expect(notice?.body, 'b', reason: approval);
        expect(notice?.approval, isNull, reason: approval);
      }
    });

    test('should drop invalid destinations, kinds and relay tags', () async {
      final invalidTag = encodeBase64UrlNoPad(
        await sha256.hash(utf8.encode('a..b')),
      );
      for (final change in <Map<String, Object?>>[
        {'conversation_id': 'a..b', 'tag': invalidTag},
        {'kind': 'inbox'},
        {'kind': 'unknown'},
        {'tag': null},
        {'tag': 123},
        {'tag': '$tag='},
        {'tag': abcTag},
      ]) {
        expect(
          await decoder.decode({...push, ...change}, key: key),
          isNull,
          reason: '$change',
        );
      }
    });

    test('should keep distinct tap IDs and replace a waiting alert', () async {
      const waiting = {
        'conversation_id': 'abc',
        'kind': 'waiting',
        'tag': abcTag,
      };
      final first = await decoder.decode(waiting, key: null);
      final other = await decoder.decode(push, key: key);
      final timeout = await decoder.decode({
        ...waiting,
        'kind': 'approval_timeout',
      }, key: null);

      expect(
        first,
        _notice('abc', abcTag, body: 'Waiting for your answer', waiting: true),
      );
      expect(other!.id, isNot(first!.id));
      expect(timeout!.id, first.id);
      expect(timeout.tag, first.tag);
    });

    test('should use the Inbox fallback without a preview', () async {
      final inboxTag = encodeBase64UrlNoPad(
        await sha256.hash(utf8.encode('inbox')),
      );
      final notice = await decoder.decode({
        'conversation_id': 'inbox',
        'kind': 'inbox',
        'message_id': '17',
        'tag': inboxTag,
      }, key: key);

      expect(notice, _notice('inbox', inboxTag, body: 'New in your Inbox'));
      expect(notice?.messageId, 17);
    });

    for (final (timeout, body) in [
      ('question_timeout', 'The question timed out'),
      ('approval_timeout', 'The approval timed out'),
    ]) {
      test('should ignore even an authentic preview for $timeout', () async {
        final sealed = await seal(
          utf8.encode('{"title":"Private","body":"Expired"}'),
          kind: timeout,
        );
        final notice = await decoder.decode({
          ...push,
          'kind': timeout,
          'preview': sealed,
        }, key: key);

        expect(notice, _notice(destination, tag, body: body));
      });
    }

    test(
      'should authenticate the conversation even with a valid tag',
      () async {
        final notice = await decoder.decode({
          ...push,
          'conversation_id': 'abc',
          'tag': abcTag,
        }, key: key);

        expect(notice, _notice('abc', abcTag, body: 'New reply'));
      },
    );

    test('should use the failure fallback when the kind changes', () async {
      final failure = {...push, 'kind': 'failure'};
      final notice = await decoder.decode(failure, key: key);

      expect(notice, _notice(destination, tag, body: 'Something went wrong'));
    });

    test('should fall back for missing, malformed or incorrect keys', () async {
      final keys = [null, Uint8List(31), Uint8List(32), Uint8List(33)];
      for (final badKey in keys) {
        expect(await decoder.decode(push, key: badKey), fallback);
      }
    });

    test('should hide previews with tampered nonce, text or MAC', () async {
      final bytes = decodeBase64Url(preview);
      for (final offset in [0, 12, bytes.length - 1]) {
        final changed = Uint8List.fromList(bytes);
        changed[offset] ^= 1;
        final notice = await decoder.decode({
          ...push,
          'preview': encodeBase64UrlNoPad(changed),
        }, key: key);

        expect(notice, fallback, reason: 'tampered byte $offset');
      }
    });

    test('should accept only canonical unpadded base64url', () async {
      final sealed = await seal(utf8.encode('{"title":"a","body":"b"}'));
      final last = sealed.length - 1;
      final alias = String.fromCharCode(sealed.codeUnitAt(last) + 1);
      final valid = await decoder.decode({
        ...push,
        'preview': sealed,
      }, key: key);
      expect(valid, _notice(destination, tag, title: 'a', body: 'b'));

      for (final invalid in [
        null,
        42,
        '',
        'A',
        'AAAA',
        preview.replaceAll('_', '/'),
        preview.replaceAll('-', '+'),
        preview.replaceFirst('_', '%5F'),
        '$sealed==',
        sealed.replaceRange(last, null, alias),
      ]) {
        expect(
          await decoder.decode({...push, 'preview': invalid}, key: key),
          fallback,
          reason: '$invalid',
        );
      }
    });

    test('should require authenticated UTF-8 JSON with two strings', () async {
      for (final plaintext in [
        [...utf8.encode('{"title":"a","body":"'), 255, 34, 125],
        utf8.encode('invalid'),
        utf8.encode('[]'),
        utf8.encode('{"title":"a"}'),
        utf8.encode('{"title":5,"body":"b"}'),
        utf8.encode('{"title":"a","body":null}'),
      ]) {
        final notice = await decoder.decode({
          ...push,
          'preview': await seal(plaintext),
        }, key: key);

        expect(notice, fallback, reason: '$plaintext');
      }
    });

    test('should limit envelopes to 2250 bytes inclusive', () async {
      final body = 'x' * 2199;
      final exact = await seal(utf8.encode('{"title":"a","body":"$body"}'));
      final large = await seal(utf8.encode('{"title":"a","body":"${body}x"}'));

      expect(
        await decoder.decode({...push, 'preview': exact}, key: key),
        _notice(destination, tag, title: 'a', body: body),
      );
      expect(
        await decoder.decode({...push, 'preview': large}, key: key),
        fallback,
      );
    });
  });
}

Matcher _notice(
  String destination,
  String tag, {
  required String body,
  String title = 'Hermes',
  bool waiting = false,
}) => isA<SystemNotice>()
    .having((n) => n.destination, 'destination', destination)
    .having((n) => n.tag, 'tag', tag)
    .having((n) => n.id, 'id', inInclusiveRange(1, 0x7fffffff))
    .having((n) => n.title, 'title', title)
    .having((n) => n.body, 'body', body)
    .having((n) => n.waiting, 'waiting', waiting);

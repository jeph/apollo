import 'dart:convert';

import 'package:apollo/live/data/sentences.dart';

const _maxAppendBytes = 500;

const closeMessage = '{"type":"session.close"}';

/// The messages that ask the voice to tell the user, in the order to send them.
List<String> sayMessages(String result, {String? requestId}) =>
    _appendMessages(result, channel: 'speakable', requestId: requestId);

/// The messages that let the voice know quietly, in the order to send them.
List<String> noteMessages(String text, {String? requestId}) =>
    _appendMessages(text, channel: 'commentary', requestId: requestId);

List<String> _appendMessages(
  String text, {
  required String channel,
  required String? requestId,
}) => [
  for (final part in splitBetweenSentences(text, maxBytes: _maxAppendBytes))
    jsonEncode({
      'type': requestId == null
          ? 'session.context.append'
          : 'delegation.context.append',
      'delegation_item_id': ?requestId,
      'channel': channel,
      'content': [
        {'type': 'input_text', 'text': part},
      ],
    }),
];

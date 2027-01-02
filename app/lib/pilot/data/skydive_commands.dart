import 'dart:convert';

import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

/// OpenAI refuses a longer text.
const maxSkydiveTextBytes = 8192;

const _cutNote = ' […] The rest is only in Apollo.';

/// Skydive forgets what it heard last, which may be half a sentence.
String audioClearMessage({required String eventId}) =>
    jsonEncode({'type': 'audio_clear', 'event_id': eventId});

String toolResultMessage(
  String callId, {
  required String eventId,
  required bool hasSucceeded,
  required String output,
}) => jsonEncode({
  'type': 'tool.result.submit',
  'event_id': eventId,
  'call_id': callId,
  'status': hasSucceeded ? 'succeeded' : 'failed',
  'output': output,
});

String textMessage(
  String text, {
  required String eventId,
  required String submissionId,
}) => jsonEncode({
  'type': 'input.text.append',
  'event_id': eventId,
  'text': text,
  'source': 'typed',
  'submission_id': submissionId,
});

/// Skydive was told to wait for a message that starts with "Hermes answered".
String textToShow(Telling telling) => switch (telling.kind) {
  NewsKind.approval =>
    'Hermes needs the user to approve something${telling.aboutRequest}. You '
        'cannot approve it and do not know more. Tell the user now that they '
        'have to decide in Apollo.',
  NewsKind.question => _fitted(
    telling.text,
    lead: 'Hermes asks the user${telling.aboutRequest}: ',
    ending:
        '\n\n${_showing(telling, 'the question')} Then pass their answer on '
        'with ask_hermes.',
  ),
  NewsKind.failure => _fitted(
    telling.text,
    lead: 'Hermes answered with a problem${telling.aboutRequest}: ',
    ending: '\n\n${_showing(telling, 'what went wrong')}',
  ),
  NewsKind.unrequested => _fitted(
    telling.text,
    lead: 'News from Hermes, not something the user just asked for: ',
    ending: '\n\n${_showing(telling, 'this')}',
  ),
  NewsKind.result => _fitted(
    telling.text,
    lead: 'Hermes answered: ',
    ending:
        '\n\nThis is the result${telling.aboutRequest}. '
        '${_showing(telling, 'it')}',
  ),
};

String noteText(String text) => _fitted(
  text,
  lead: 'Only for your information, so show nothing about it: ',
);

String typedText(String text) => _fitted(
  text,
  lead:
      'The user typed this to Hermes, who answers it. It is only for your '
      'information, so do nothing about it: ',
);

String _showing(Telling telling, String what) {
  final how = telling.isSummary
      ? 'only the key points in a few short lines'
      : what;
  return telling.reason == TellingReason.isNew
      ? 'Show $how to the user now.'
      : 'If you have not done so yet, show $how to the user now.';
}

String _fitted(String text, {required String lead, String ending = ''}) {
  final parts = splitBetweenSentences(
    text,
    maxBytes: maxSkydiveTextBytes - bytesOf('$lead$_cutNote$ending'),
  );
  final note = parts.length > 1 ? _cutNote : '';
  return '$lead${parts.firstOrNull ?? ''}$note$ending';
}

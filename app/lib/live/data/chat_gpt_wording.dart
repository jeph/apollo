import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

const _maxRequestBytes = 120;

const gapInText = ' […] ';
const noteLead = 'Progress, only for when the user asks: ';
const typedLead =
    'The user typed this to Hermes, who answers it himself. It is only for you '
    'to know, so say nothing about it now: ';
const restLead = 'More of the last result, only for questions: ';

/// The sentences decide whether the voice tells something. They were chosen in
/// real calls, so try a change in one.
String leadOf(Telling telling) => switch (telling.reason) {
  _ when telling.kind == NewsKind.approval =>
    'Hermes needs the user to approve something${_aboutRequest(telling)}. '
        'You cannot approve it and do not know more. Tell the user now to look '
        'at the buttons on the screen.',
  TellingReason.wasSkipped =>
    'The user has not heard this yet. Tell them now: ',
  TellingReason.wasCutOff =>
    'The user interrupted you while you told them this. Tell them only what '
        'you have not said yet, or say nothing if you have said it all: ',
  TellingReason.isNew
      when telling.isSummary && telling.kind != NewsKind.question =>
    '${_orderFor(telling)} the outcome in at most 30 words, and anything they '
        'must decide or do. Keep the details for questions: ',
  TellingReason.isNew => '${_orderFor(telling)}: ',
};

String _orderFor(Telling telling) => switch (telling.kind) {
  NewsKind.question =>
    'Hermes needs an answer from the user${_aboutRequest(telling)}. '
        'Ask the user now',
  NewsKind.unrequested =>
    'News from Hermes, not something the user just asked for. '
        'Tell the user now',
  _ => 'New result from Hermes${_aboutRequest(telling)}. Tell the user now',
};

String _aboutRequest(Telling telling) {
  final request = telling.request;
  if (request == null || request.trim().isEmpty) return '';
  final parts = splitBetweenSentences(request, maxBytes: _maxRequestBytes);
  return ' for "${parts.first}${parts.length > 1 ? '…' : ''}"';
}

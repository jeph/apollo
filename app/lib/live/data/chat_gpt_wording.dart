import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

const _maxRequestBytes = 120;

const gapInText = ' […] ';
const noteLead = 'Progress, only for when the user asks: ';
const typedLead =
    'The user typed this to Hermes, who answers it himself. It is only for you '
    'to know, so say nothing about it now: ';
const restLead =
    'Part of the next result from Hermes. Say nothing about it until you have '
    'the full result: ';

const _fullLead = 'You now have the full result. ';

/// The sentences decide whether the voice tells something. They were chosen in
/// real calls, so try a change in one.
String leadOf(
  Telling telling, {
  bool isRestKnown = false,
}) => switch (telling.reason) {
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
    '${_originOf(telling)} ${isRestKnown ? _fullLead : ''}Tell the user now, '
        'in your own words, only the key points: the answer, the main reasons '
        'with the numbers behind them, and anything they must decide or do. '
        "Don't read it out or go through every detail. Keep the rest for "
        'questions: ',
  TellingReason.isNew when telling.kind == NewsKind.question =>
    '${_originOf(telling)} Ask the user now: ',
  TellingReason.isNew => '${_originOf(telling)} Tell the user now: ',
};

String _originOf(Telling telling) => switch (telling.kind) {
  NewsKind.question =>
    'Hermes needs an answer from the user${_aboutRequest(telling)}.',
  NewsKind.unrequested =>
    'News from Hermes, not something the user just asked for.',
  _ => 'New result from Hermes${_aboutRequest(telling)}.',
};

String _aboutRequest(Telling telling) {
  final request = telling.request;
  if (request == null || request.trim().isEmpty) return '';
  final parts = splitBetweenSentences(request, maxBytes: _maxRequestBytes);
  return ' for "${parts.first}${parts.length > 1 ? '…' : ''}"';
}

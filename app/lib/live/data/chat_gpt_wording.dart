import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/screen_share.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

const _maxRequestBytes = 120;

const gapInText = ' […] ';
const noteLead = 'Progress, only for when the user asks: ';
const typedLead =
    'The user typed this to Hermes, who answers it himself. It is only for you '
    'to know, so say nothing about it now: ';
const restLead = 'More of the last result, only for questions: ';

const screenLead = "The user's screen now, only for when they ask: ";
const restOfScreenLead = "More of the user's screen now: ";

/// Chosen in real calls. The instructions of a call can't change while it
/// goes on, so the voice learns here what to do with a shared screen.
String textOnScreen(ScreenReport report) => switch (report) {
  ScreenShared() =>
    'The user now shares their screen with you. You get a note with what is on '
        'it whenever it changes. Answer questions about the screen yourself, '
        'at once, from the newest note only. If they ask something while a new '
        "note is still on its way, or the note doesn't have the answer, hand "
        'that question over and say "Let me look." Never hand over a question '
        'you have already answered, also when the screen changes. Never answer '
        "from an older note. Never mention the notes, and don't talk about the "
        'screen until the user asks.',
  ScreenNotShared() =>
    "The user didn't share their screen, so you still can't see it. Don't ask "
        'for it again by yourself.',
  ScreenMovedOn() =>
    "The user's screen has just changed. The earlier note is out of date. A "
        'new one follows.',
  ScreenDescribed(:final text) => '$screenLead$text',
  ScreenOutOfSight(obstacle: ScreenObstacle.blocked) =>
    "You can't see the user's screen right now, because the app on it doesn't "
        'let itself be shown. The earlier note is out of date. Only if they '
        "ask about the screen, say that you can't see this app.",
  ScreenOutOfSight(obstacle: ScreenObstacle.hidden) =>
    "You can't see the user's screen right now, because the app they share "
        "isn't open. The earlier note is out of date. Only if they ask about "
        "the screen, say that you can't see it until they go back to that app.",
  ScreenNoLongerShared() =>
    "The user no longer shares their screen, so you can't see it any more. All "
        'notes about it are out of date. Never answer from them.',
};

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

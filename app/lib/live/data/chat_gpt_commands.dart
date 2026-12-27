import 'dart:convert';
import 'dart:math' as math;

import 'package:apollo/live/data/chat_gpt_wording.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

/// OpenAI drops a text with more than 500 tokens. Normal text in any language
/// needs fewer for this many bytes.
const usualTextBytes = 1000;

/// Fits any text, because a token has at least one byte.
const safeTextBytes = 500;

const _maxPieceBytes = 200;

/// Enough for a beginning and an end, however little room there is.
const _fewestPieces = 4;
const _shareOfBeginning = 0.6;

/// Not measured. More of a long result is only in the chat.
const _maxRestBytes = 8000;

const closeMessage = '{"type":"session.close"}';

enum VoiceTextChannel { speakable, commentary }

String textMessage(String text, {required VoiceTextChannel channel}) =>
    jsonEncode({
      'type': 'session.context.append',
      'channel': channel.name,
      'content': [
        {'type': 'input_text', 'text': text},
      ],
    });

/// One text, because the voice reads all of it aloud when it comes in several.
/// Leaves out the middle of what doesn't fit.
String textToTell(Telling telling, {required int maxBytes}) {
  final (:lead, :outline, rest: _, isComplete: _) = _split(telling, maxBytes);
  return '$lead$outline';
}

/// The part of the news that is in [textToTell].
String outlineOf(Telling telling, {required int maxBytes}) =>
    _split(telling, maxBytes).outline;

/// What [textToTell] left out.
String restOf(Telling telling, {required int maxBytes}) =>
    _split(telling, maxBytes).rest;

typedef _Split = ({String lead, String outline, String rest, bool isComplete});

_Split _split(Telling telling, int maxBytes) {
  final split = _splitAfter(
    leadOf(telling, isRestKnown: true),
    telling.text,
    maxBytes,
  );
  if (split.rest.isNotEmpty && split.isComplete) return split;
  return _splitAfter(leadOf(telling), telling.text, maxBytes);
}

/// Keeps the beginning and the end, which often says what is still needed.
_Split _splitAfter(String lead, String text, int maxBytes) {
  final room = maxBytes - bytesOf(lead);
  if (bytesOf(text) <= room) {
    return (lead: lead, outline: text, rest: '', isComplete: true);
  }
  var left = room - bytesOf(gapInText);
  final pieces = splitBetweenSentences(
    text,
    maxBytes: math.min(_maxPieceBytes, left ~/ _fewestPieces),
  );
  final sizes = [for (final piece in pieces) bytesOf(piece) + 1];
  final leftForEnd = left * (1 - _shareOfBeginning);
  var start = 0;
  while (start < pieces.length && left - sizes[start] >= leftForEnd) {
    left -= sizes[start++];
  }
  var end = pieces.length;
  while (end > start && left >= sizes[end - 1]) {
    left -= sizes[--end];
  }
  final beginning = pieces.take(start).join(' ');
  final ending = pieces.skip(end).join(' ');
  final middle = splitBetweenSentences(
    pieces.sublist(start, end).join(' '),
    maxBytes: _maxRestBytes,
  );
  return (
    lead: lead,
    outline: '$beginning$gapInText$ending',
    rest: middle.firstOrNull ?? '',
    isComplete: middle.length <= 1,
  );
}

int bytesOf(String text) => utf8.encode(text).length;

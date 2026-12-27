import 'package:apollo/live/data/chat_gpt_commands.dart';
import 'package:apollo/live/data/chat_gpt_wording.dart';
import 'package:apollo/live/domain/screen_report.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

typedef _SentText = ({int bytes, void Function() sendShorter});

/// Gives texts to the voice, and gives one again in a shorter form when it had
/// too many tokens. OpenAI confirms every other text.
final class VoiceTexts(final void Function(String message) _send) {
  final _unconfirmed = <_SentText>[];
  final _textsWithManyTokens = <String>{};
  int _screenReports = 0;

  void tell(Telling telling) => _give(
    textToTell(telling, maxBytes: _maxBytesFor(telling)),
    channel: VoiceTextChannel.speakable,
    sendShorter: () {
      _textsWithManyTokens.add(telling.text);
      tell(telling);
    },
  );

  void noteRest(Telling telling) {
    final maxBytes = _maxBytesFor(telling);
    _giveQuietly(
      restOf(telling, maxBytes: maxBytes),
      lead: restLead,
      maxBytes: maxBytes,
    );
  }

  void note(String text) =>
      _giveQuietly(text, lead: noteLead, maxBytes: usualTextBytes);

  void noteTyped(String text) =>
      _giveQuietly(text, lead: typedLead, maxBytes: usualTextBytes);

  void noteScreen(ScreenReport report) {
    final number = ++_screenReports;
    _give(
      textOnScreen(report),
      channel: VoiceTextChannel.commentary,
      sendShorter: () {
        if (number != _screenReports || report is! ScreenDescribed) return;
        final [first, ...rest] = splitBetweenSentences(
          report.text,
          maxBytes: safeTextBytes - bytesOf(screenLead),
        );
        noteScreen(ScreenDescribed(first));
        for (final part in rest) {
          _giveQuietly(part, lead: restOfScreenLead, maxBytes: safeTextBytes);
        }
      },
    );
  }

  void onAccepted() {
    if (_unconfirmed.isNotEmpty) _unconfirmed.removeAt(0);
  }

  /// OpenAI doesn't say which text it was. It answers in order, so it was the
  /// oldest one that can have too many.
  void onTooManyTokens() {
    final index = _unconfirmed.indexWhere((text) => text.bytes > safeTextBytes);
    if (index < 0) return;
    _unconfirmed.removeAt(index).sendShorter();
  }

  int _maxBytesFor(Telling telling) =>
      _textsWithManyTokens.contains(telling.text)
      ? safeTextBytes
      : usualTextBytes;

  void _giveQuietly(
    String text, {
    required String lead,
    required int maxBytes,
  }) {
    final parts = splitBetweenSentences(
      text,
      maxBytes: maxBytes - bytesOf(lead),
    );
    for (final part in parts) {
      _give(
        '$lead$part',
        channel: VoiceTextChannel.commentary,
        sendShorter: () =>
            _giveQuietly(part, lead: lead, maxBytes: safeTextBytes),
      );
    }
  }

  void _give(
    String text, {
    required VoiceTextChannel channel,
    required void Function() sendShorter,
  }) {
    _unconfirmed.add((bytes: bytesOf(text), sendShorter: sendShorter));
    _send(textMessage(text, channel: channel));
  }
}

import 'package:apollo/live/data/chat_gpt_commands.dart';
import 'package:apollo/live/data/chat_gpt_wording.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/live/domain/telling.dart';

typedef _SentText = ({int bytes, void Function() sendShorter});

/// Gives texts to the voice, and gives one again in a shorter form when it had
/// too many tokens. OpenAI confirms every other text.
final class VoiceTexts(final void Function(String message) _send) {
  final _unconfirmed = <_SentText>[];
  final _textsWithManyTokens = <String>{};
  final _knownRests = <String>{};

  /// What is too long for one text goes first, so that the voice knows all of
  /// it when it begins to tell.
  void tell(Telling telling) {
    final maxBytes = _maxBytesFor(telling);
    if (telling.reason == TellingReason.isNew) {
      _giveRest(restOf(telling, maxBytes: maxBytes));
    }
    _give(
      textToTell(telling, maxBytes: maxBytes),
      channel: VoiceTextChannel.speakable,
      sendShorter: () => _tellShorter(telling, maxBytes: maxBytes),
    );
  }

  /// The voice already knows the rest, so only what was dropped goes again.
  /// Without the request, there is more room for it.
  void _tellShorter(Telling telling, {required int maxBytes}) {
    final outline = outlineOf(telling, maxBytes: maxBytes);
    _textsWithManyTokens.addAll([telling.text, outline]);
    tell(
      Telling(
        kind: telling.kind,
        text: outline,
        reason: telling.reason,
        isSummary: telling.isSummary,
      ),
    );
  }

  /// In parts that OpenAI never drops, because one sent again would come after
  /// the result.
  void _giveRest(String rest) {
    if (!_knownRests.add(rest)) return;
    _giveQuietly(rest, lead: restLead, maxBytes: safeTextBytes);
  }

  void note(String text) =>
      _giveQuietly(text, lead: noteLead, maxBytes: usualTextBytes);

  void noteTyped(String text) =>
      _giveQuietly(text, lead: typedLead, maxBytes: usualTextBytes);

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

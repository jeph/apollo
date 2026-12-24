import 'package:apollo/live/domain/news.dart';
import 'package:meta/meta.dart';

enum TellingReason { isNew, wasSkipped, wasCutOff }

/// One attempt to have the voice tell the user something.
@immutable
final class Telling {
  const new({
    required this.kind,
    required this.text,
    this.request,
    this.reason = TellingReason.isNew,
    this.isSummary = false,
    this.isShortened = false,
  });

  final NewsKind kind;

  /// Empty for [NewsKind.approval].
  final String text;
  final String? request;

  /// After [TellingReason.wasCutOff], the voice only tells what is missing.
  final TellingReason reason;

  /// Whether the voice sums up `text` instead of telling all of it.
  final bool isSummary;

  /// Whether the end of the text is only in the chat.
  final bool isShortened;

  @override
  bool operator ==(Object other) =>
      other is Telling &&
      kind == other.kind &&
      text == other.text &&
      request == other.request &&
      reason == other.reason &&
      isSummary == other.isSummary &&
      isShortened == other.isShortened;

  @override
  int get hashCode =>
      Object.hash(kind, text, request, reason, isSummary, isShortened);

  @override
  String toString() =>
      'Telling(kind: $kind, reason: $reason, length: ${text.length}, '
      'isSummary: $isSummary, isShortened: $isShortened)';
}

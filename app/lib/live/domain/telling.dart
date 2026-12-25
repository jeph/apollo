import 'package:apollo/live/domain/news.dart';
import 'package:meta/meta.dart';

enum TellingReason { isNew, wasSkipped, wasCutOff }

/// One attempt to have the voice tell the user something.
@immutable
final class const Telling({
  required final NewsKind kind,

  /// Empty for [NewsKind.approval].
  required final String text,
  final String? request,

  /// After [TellingReason.wasCutOff], the voice only tells what is missing.
  final TellingReason reason = TellingReason.isNew,

  /// Whether the voice sums up `text` instead of telling all of it.
  final bool isSummary = false,
}) {
  @override
  bool operator ==(Object other) =>
      other is Telling &&
      kind == other.kind &&
      text == other.text &&
      request == other.request &&
      reason == other.reason &&
      isSummary == other.isSummary;

  @override
  int get hashCode => Object.hash(kind, text, request, reason, isSummary);

  @override
  String toString() =>
      'Telling(kind: $kind, reason: $reason, length: ${text.length}, '
      'isSummary: $isSummary)';
}

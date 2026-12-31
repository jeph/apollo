import 'package:apollo/live/domain/news.dart';
import 'package:apollo/live/domain/sentences.dart';
import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

const _maxRequestBytes = 120;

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
}) with ValueEquality {
  /// Such as ` for "Find a table"`, or empty without a request.
  String get aboutRequest {
    final request = this.request;
    if (request == null || request.trim().isEmpty) return '';
    final parts = splitBetweenSentences(request, maxBytes: _maxRequestBytes);
    return ' for "${parts.first}${parts.length > 1 ? '…' : ''}"';
  }

  @override
  List<Object?> get fields => [kind, text, request, reason, isSummary];

  @override
  String toString() =>
      'Telling(kind: $kind, reason: $reason, length: ${text.length}, '
      'isSummary: $isSummary)';
}

import 'dart:typed_data';

import 'package:apollo/shared/value_equality.dart';
import 'package:meta/meta.dart';

/// A fast model that reads pictures of the shared screen. Throws a
/// [LookFailure].
abstract interface class ScreenReader() {
  /// Null when there is nothing to tell.
  Future<String?> describe(Uint8List jpeg);

  /// Null when the question is for Hermes. That is every request to do
  /// something, and every question the picture doesn't fully answer.
  Future<String?> answer(String question, Uint8List jpeg);
}

enum LookProblem { notSignedIn, usedUp, unavailable }

@immutable
final class const LookFailure(final LookProblem problem)
    with ValueEquality
    implements Exception {
  @override
  List<Object?> get fields => [problem];

  @override
  String toString() => 'LookFailure(${problem.name})';
}

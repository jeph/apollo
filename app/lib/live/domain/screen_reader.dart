import 'dart:typed_data';

import 'package:meta/meta.dart';

/// A fast model that reads pictures of the shared screen. Throws a
/// [LookFailure].
abstract interface class ScreenReader {
  /// Null when there is nothing to tell.
  Future<String?> describe(Uint8List jpeg);

  /// Null when the question is for Hermes. That is every request to do
  /// something, and every question the picture doesn't fully answer.
  Future<String?> answer(String question, Uint8List jpeg);
}

enum LookProblem {
  notSignedIn(isLasting: true),
  usedUp(isLasting: true),
  pluginTooOld(isLasting: true),
  tooSlow(isLasting: false),
  unavailable(isLasting: false);

  new({required this.isLasting});

  /// The next picture would fail too, so there is no point in sending it.
  final bool isLasting;
}

@immutable
final class LookFailure implements Exception {
  const new(this.problem);

  final LookProblem problem;

  @override
  bool operator ==(Object other) =>
      other is LookFailure && problem == other.problem;

  @override
  int get hashCode => problem.hashCode;

  @override
  String toString() => 'LookFailure(${problem.name})';
}

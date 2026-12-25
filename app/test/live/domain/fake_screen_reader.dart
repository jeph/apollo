import 'dart:async';
import 'dart:typed_data';

import 'package:apollo/live/domain/screen_reader.dart';

/// Knows pictures by their first byte.
final class FakeScreenReader implements ScreenReader {
  final notes = <int, Completer<String?>>{};
  final questions = <(String, int)>[];
  Future<String?> Function() reply = () async => null;

  @override
  Future<String?> describe(Uint8List jpeg) =>
      (notes[jpeg.first] = Completer()).future;

  @override
  Future<String?> answer(String question, Uint8List jpeg) {
    questions.add((question, jpeg.first));
    return reply();
  }
}

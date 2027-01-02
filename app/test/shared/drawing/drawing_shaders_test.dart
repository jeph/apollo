import 'dart:async';

import 'package:apollo/shared/drawing/drawing_shaders.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Drawing shaders', () {
    test('should compile each one only once, also while it loads', () async {
      final compiled = <List<String>>[];
      final shaders = DrawingShaders(
        compile: (names, {required inPictures}) async => compiled.add(names),
      );

      await Future.wait([
        shaders.load(['hat_fez_draw', 'hat_fez_shade']),
        shaders.load(['hat_fez_draw', 'pip_back']),
      ]);

      expect(compiled, [
        ['hat_fez_draw', 'hat_fez_shade'],
        ['pip_back'],
      ]);
    });

    test('should be ready only once it has been compiled elsewhere', () async {
      final compiled = Completer<void>();
      final shaders = DrawingShaders(
        compile: (_, {required inPictures}) => compiled.future,
      );

      final loading = shaders.load(['hat_fez_draw']);
      await pumpEventQueue();
      expect(() => shaders['hat_fez_draw'], throwsStateError);
      compiled.complete();
      await loading;

      expect(shaders['hat_fez_draw'], isNotNull);
    });
  });
}
